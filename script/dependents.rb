# frozen_string_literal: true

# Runs what depends on this library against it, and prints what each declares beside what each answered: the three
# published gems that depend on it, and the three projects outside RubyGems found calling it. The version each gem is
# held at is fixed here, so a new release of a dependent is a deliberate bump rather than a red build nobody asked for.
#
#   ruby script/dependents.rb                         # fetch the gems, run them against this tree
#   ruby script/dependents.rb --gem system-1.0.0.gem  # answer from that built gem's own files, and say so
#   ruby script/dependents.rb --lib DIR               # answer from another tree
#   ruby script/dependents.rb --gems DIR              # read gems already unpacked there instead of fetching them
#
# Two of the three declare a requirement this tree does not satisfy (`rbgo` pins `~> 0.1.3`), which is the point: the
# check finds out whether their calls still work, not whether RubyGems would resolve them.

require 'fileutils'
require 'optparse'
require 'open3'
require 'pathname'
require 'rubygems/package'
require 'tmpdir'

ROOT = Pathname.new(__dir__).join('..').expand_path

# Each dependent: the gem and the version held still, the file its call lives in, the call a reader sees, and the
# comparison that shows the call answered rather than fell back to its own rescue.
DEPENDENTS = [
  {
    :gem => 'sys_lib_detector',
    :version => '0.2.2',
    :file => 'sys_lib_detector/system_detector',
    :whose => 'SysLibDetector::SystemDetector.get_os_name',
    :program => <<~RUBY
      answer = SysLibDetector::SystemDetector.get_os_name
      expected = System::OS.name
      unless answer.is_a?(Symbol) && answer == expected
        abort "answered \#{answer.inspect}, where this library gives \#{expected.inspect}"
      end
      print answer.inspect
    RUBY
  },
  {
    :gem => 'rbgo',
    :version => '0.3.3',
    :file => 'rbgo',
    :whose => 'Rbgo::CoRun::Scheduler#num_thread',
    # Its own line is `System::CPU.count rescue 8`, so the 8 is what an unanswered count would look like, and a runner
    # with eight CPUs is the one host that could hide a failure here.
    :program => <<~RUBY
      answer = Rbgo::CoRun::Scheduler.instance.num_thread
      expected = System::CPU.count
      abort "answered \#{answer.inspect}, where the count is \#{expected.inspect}" unless answer == expected
      print answer.inspect
    RUBY
  },
  {
    :gem => 'rack-jsonz',
    :version => '0.0.3',
    :file => 'rack/jsonz/cpu',
    :whose => 'Rack::Jsonz::CPU#metrics',
    :program => <<~RUBY
      answer = Rack::Jsonz::CPU.new.metrics[:count]
      expected = System::CPU.count.to_f
      abort "answered \#{answer.inspect}, where the count is \#{expected.inspect}" unless answer == expected
      print answer.inspect
    RUBY
  }
].freeze

# The projects outside RubyGems that were found calling this library, each with the one line it has. These are the
# callers whose code nobody is watching, so a line that stops working is caught here as well as by the gems.
USERS = [
  {
    :project => 'pepe454/CompModelMatch',
    :file => 'docker/puma.rb',
    :whose => 'System::CPU.count',
    :program => <<~RUBY
      answer = System::CPU.count
      abort "answered \#{answer.inspect}, not a count" unless answer.is_a?(Integer) && answer.positive?
      print answer.inspect
    RUBY
  },
  {
    :project => 'reitzig/scripts',
    :file => 'music2thumb.rb',
    :whose => 'System::CPU.count',
    :program => <<~RUBY
      answer = System::CPU.count
      abort "answered \#{answer.inspect}, not a count" unless answer.is_a?(Integer) && answer.positive?
      print answer.inspect
    RUBY
  },
  {
    :project => 'RyanScottLewis/ps2',
    :file => 'tmp/generate_codes.rb',
    :whose => 'System::CPU.count * 4',
    :program => <<~RUBY
      answer = System::CPU.count * 4
      abort "answered \#{answer.inspect}, not four times a count" unless answer.is_a?(Integer) && answer.positive?
      print answer.inspect
    RUBY
  }
].freeze

# The dependencies of a dependent that are not this library: `rbgo` loads a non-blocking IO layer for a scheduler this
# check never runs, and `rack-jsonz` reads the load average through a native extension. Neither is under test, and both
# would have to be installed and compiled on every runner, so each is replaced by the smallest thing that lets the call
# be reached. A dependent's own call is what is being checked, and it runs unmodified.
STUBS = {
  'nio.rb' => "module Nio\nend\n",
  'usagewatch_ext.rb' => "module Usagewatch\n  def self.uw_load\n    0.0\n  end\nend\n"
}.freeze

# A gem unpacked into the working directory, fetched at the version held still unless it is there already.
def fetch(gem, version, into)
  unpacked = into.join("#{gem}-#{version}")
  return unpacked if unpacked.directory?

  output, status = Open3.capture2e('gem', 'fetch', gem, '--version', version, '--quiet', :chdir => into.to_s)
  raise "gem fetch #{gem} --version #{version} failed:\n#{output}" unless status.success?

  FileUtils.rm_rf(unpacked)
  output, status = Open3.capture2e('gem', 'unpack', into.join("#{gem}-#{version}.gem").to_s, :chdir => into.to_s)
  raise "gem unpack #{gem} failed:\n#{output}" unless status.success?

  unpacked
end

# The library inside a built gem, unpacked where a child can load it, and the version that gem states for itself.
#
# The file is read in this process rather than by starting `gem unpack`: on Windows that command is a batch file, which
# a child of JRuby cannot start, so the check answered for this tree's gems on Linux and died on the same file on
# Windows. Every gem states its version in its own specification, and a gem built before this library moved the constant
# into `lib/system/version.rb` states it nowhere else, so the specification is where it is read.
def unpack(artefact, into)
  package = read(artefact, into)

  library = into.join('lib')
  raise "#{artefact} carries no lib directory" unless library.directory?

  [library, package.spec.version.to_s]
end

# The gem read and extracted, or one line naming the file it could not read: the extraction opens the file too, so it is
# inside the rescue with the parse rather than after it, where a path nothing wrote was a RubyGems stack with the
# extraction buried in it.
def read(artefact, into)
  package = Gem::Package.new(artefact.to_s)
  package.extract_files(into.to_s)

  package
rescue StandardError => e
  raise "#{artefact} is not a gem this check can read: #{e.message}"
end

# What a dependent declares about this library, so a reader sees the pin the call is running against.
def declared(directory)
  gemspec = Dir.glob(directory.join('*.gemspec')).first
  return 'no gemspec' unless gemspec

  match = File.read(gemspec, :encoding => Encoding::UTF_8)
              .match(/add_dependency\(?\s*['"]system['"](?:,\s*['"]([^'"]+)['"])?/)
  return 'no requirement stated' unless match

  match[1] || 'any version'
end

# The child that loads this library, whatever the entry needs beside it, and the call itself. A run against a built gem
# says which version it must see, so a child that quietly loaded another copy fails rather than passes.
#
# The script travels on the child's standard input rather than in `-e`: Windows serves an interpreter through a batch
# file, whose shell drops the double quotes a command-line argument holds, so a program sent that way runs as something
# else and this check would report a dependent as broken for a reason that is not the dependent's.
def run(entry, lib, stubs, version)
  preamble = entry.fetch(:requires, []).map { |file| "require #{file.inspect}" }
  if version
    message = "loaded \#{System::VERSION}, not the built #{version}"
    preamble << "abort #{message.inspect} unless System::VERSION == #{version.inspect}"
  end

  source = <<~RUBY
    require 'system'
    #{preamble.join("\n")}
    #{entry.fetch(:program)}
  RUBY

  load_path = [lib, *entry.fetch(:paths, []), stubs].flat_map { |path| ['-I', path.to_s] }

  Open3.capture2e(RbConfig.ruby, '-W0', *load_path, '-', :stdin_data => source)
end

lib = ROOT.join('lib')
gems = nil
artefact = nil

begin
  OptionParser.new do |parser|
    parser.banner = 'usage: ruby script/dependents.rb [--gem PATH] [--lib DIR] [--gems DIR]'
    parser.on('--gem PATH', 'the artefact to publish, whose files the callers are run against') do |path|
      artefact = Pathname.new(path).expand_path
    end
    parser.on('--lib DIR', 'this library, which defaults to the one beside this script') do |dir|
      lib = Pathname.new(dir).expand_path
    end
    parser.on('--gems DIR', 'a directory holding the dependent gems already unpacked') do |dir|
      gems = Pathname.new(dir).expand_path
    end
  end.parse!
rescue OptionParser::ParseError => e
  warn "dependents: #{e.message} (--gem PATH, --lib DIR, --gems DIR)"
  exit 2
end

unless ARGV.empty?
  warn "dependents: #{ARGV.first} is not an option (--gem PATH, --lib DIR, --gems DIR)"
  exit 2
end

# One entry, run in a child and printed with what it declares, answering whether it was refused.
def refused?(entry, lib, stubs, version, printed)
  output, status = run(entry, lib, stubs, version)

  if status.success?
    puts "ok: #{printed} answered #{output.strip}"
    false
  else
    warn "refused: #{printed}: #{output.strip}"
    true
  end
end

# The gems that declare a dependency on this library, each fetched unless a directory of them was named.
def answer_dependents(lib, stubs, gems, temporary, version)
  DEPENDENTS.count do |dependent|
    name = dependent.fetch(:gem)
    unpacked = fetch(name, dependent.fetch(:version), gems || temporary)
    entry = dependent.merge(:requires => [dependent.fetch(:file)], :paths => [unpacked.join('lib')])
    printed = "#{name} #{dependent.fetch(:version)} (#{declared(unpacked)}): #{dependent.fetch(:whose)}"

    refused?(entry, lib, stubs, version, printed)
  end
end

# The projects outside RubyGems found calling this library, each run from its own file.
def answer_users(lib, stubs, version)
  USERS.count do |user|
    printed = "#{user.fetch(:project)} #{user.fetch(:file)} (#{user.fetch(:whose)})"

    refused?(user, lib, stubs, version, printed)
  end
end

Dir.mktmpdir('system-dependents') do |temporary|
  temporary = Pathname.new(temporary)
  stubs = temporary.join('stubs')
  FileUtils.mkdir_p(stubs)
  STUBS.each { |name, source| stubs.join(name).write(source) }

  version = nil
  if artefact
    lib, version = begin
      unpack(artefact, temporary)
    rescue RuntimeError => e
      abort "dependents: #{e.message}"
    end
    puts "answering from #{artefact.basename}, which states #{version}"
  end

  abort "dependents: #{lib} is not a library directory" unless lib.join('system.rb').exist?

  refused = answer_dependents(lib, stubs, gems, temporary, version)
  puts "dependents: #{DEPENDENTS.size - refused} of #{DEPENDENTS.size} answered"

  users_refused = answer_users(lib, stubs, version)
  puts "users: #{USERS.size - users_refused} of #{USERS.size} answered"

  exit(refused.zero? && users_refused.zero? ? 0 : 1)
end
