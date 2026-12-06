# frozen_string_literal: true

# Runs the three published gems that depend on this one against this tree, and prints what each declares about this
# library beside what each answered. The version each is held at is fixed here, so a new release of a dependent is a
# deliberate bump rather than a red build nobody asked for.
#
#   ruby script/dependents.rb                 # fetch the three, run them against this tree
#   ruby script/dependents.rb --lib DIR       # answer from another tree
#   ruby script/dependents.rb --gems DIR      # read gems already unpacked there instead of fetching them
#
# Two of the three declare a requirement this tree does not satisfy (`rbgo` pins `~> 0.1.3`), which is the point: the
# check finds out whether their calls still work, not whether RubyGems would resolve them.

require 'fileutils'
require 'open3'
require 'pathname'
require 'tmpdir'

ROOT = Pathname.new(__dir__).join('..').expand_path

# Each dependent: the gem and the version held still, the file its call lives in, the comment a reader sees, and the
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

# The dependencies of a dependent that are not this library: `rbgo` loads a non-blocking IO layer for a scheduler this
# check never runs, and `rack-jsonz` reads the load average through a native extension. Neither is under test, and both
# would have to be installed and compiled on every runner, so each is replaced by the smallest thing that lets the call
# be reached. A dependent's own call is what is being checked, and it runs unmodified.
STUBS = {
  'nio.rb' => "module Nio\nend\n",
  'usagewatch_ext.rb' => "module Usagewatch\n  def self.uw_load\n    0.0\n  end\nend\n"
}.freeze

# The least the check needs of a directory: where the gems are, and where this library answers from.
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

# What a dependent declares about this library, so a reader sees the pin the call is running against.
def declared(directory)
  gemspec = Dir.glob(directory.join('*.gemspec')).first
  return 'no gemspec' unless gemspec

  match = File.read(gemspec, :encoding => Encoding::UTF_8)
              .match(/add_dependency\(?\s*['"]system['"](?:,\s*['"]([^'"]+)['"])?/)
  return 'no requirement stated' unless match

  match[1] || 'any version'
end

# The child that loads this tree, the dependent's own file, and whatever it needs to be reachable.
def run(dependent, unpacked, lib, stubs)
  source = <<~RUBY
    require 'system'
    require #{dependent.fetch(:file).inspect}
    #{dependent.fetch(:program)}
  RUBY

  load_path = [lib, unpacked.join('lib'), stubs].flat_map { |path| ['-I', path.to_s] }

  Open3.capture2e(RbConfig.ruby, '-W0', *load_path, '-e', source)
end

arguments = ARGV.dup
lib = ROOT.join('lib')
gems = nil

until arguments.empty?
  case (argument = arguments.shift)
  when '--lib' then lib = Pathname.new(arguments.shift).expand_path
  when '--gems' then gems = Pathname.new(arguments.shift).expand_path
  when '--help', '-h'
    puts 'usage: ruby script/dependents.rb [--lib DIR] [--gems DIR]'
    exit 0
  else
    warn "dependents: #{argument} is not an option (--lib DIR, --gems DIR)"
    exit 2
  end
end

abort "dependents: #{lib} is not a library directory" unless lib.join('system.rb').exist?

Dir.mktmpdir('system-dependents') do |temporary|
  stubs = Pathname.new(temporary).join('stubs')
  FileUtils.mkdir_p(stubs)
  STUBS.each { |name, source| stubs.join(name).write(source) }

  refused = 0

  DEPENDENTS.each do |dependent|
    name = dependent.fetch(:gem)
    version = dependent.fetch(:version)
    unpacked = fetch(name, version, gems || Pathname.new(temporary))

    output, status = run(dependent, unpacked, lib, stubs)
    if status.success?
      puts "ok: #{name} #{version} (#{declared(unpacked)}): #{dependent.fetch(:whose)} #{output.strip}"
    else
      refused += 1
      warn "refused: #{name} #{version} (#{declared(unpacked)}): #{dependent.fetch(:whose)}: #{output.strip}"
    end
  end

  puts "dependents: #{DEPENDENTS.size - refused} of #{DEPENDENTS.size} answered"
  exit(refused.zero? ? 0 : 1)
end
