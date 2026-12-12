# frozen_string_literal: true

# Checks that the gem RubyGems serves is the one this tree built: the bytes it serves, and the answers they give a
# caller who has nothing but the gem. Every other check here reads a gem built from a tree; this is the one that reads
# the served copy, so a file left out of the build, or a require that only works in a checkout, fails here rather than
# in a user's application.
#
#   ruby script/published_gem.rb --version 1.0.0 --digest SHA256 --bytes 28672
#   ruby script/published_gem.rb --version 1.0.0 --digest SHA256 --bytes 28672 --gem-file system-1.0.0.gem
#   ruby script/published_gem.rb --version 1.0.0 --digest SHA256 --bytes 28672 --from /tmp/served
#
# The two figures are the ones the release body states. `--gem-file` checks a file the caller already has instead of
# fetching one, which is how a fault is shown to this check. `--from DIR` says the file a fetch would have written is
# already in `DIR`, which is how the fetched route is stated without a network. Whichever route it takes, the file is
# found in the directory it arrived in rather than named here: the gem's name is RubyGems' to state. The file is
# installed into an empty gem directory and asked from a directory that holds nothing, which is what a caller who typed
# `gem install system` has.

require 'digest'
require 'fileutils'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# The file the release serves, and the copy a caller would have of it.
class PublishedGem
  # The version the release publishes, the digest and size it states for the file, and where that file is if the
  # caller has it already.
  def initialize(version:, digest:, bytes:, gem_file: nil, from: nil)
    @version = version
    @digest = digest
    @bytes = bytes
    @gem_file = gem_file
    @from = from
  end

  # Run every check, printing one line each, and return the number of them that refused.
  def run
    Dir.mktmpdir('system-published') do |temporary|
      @temporary = Pathname.new(temporary)
      @file = served

      refusals = 0
      checks.each do |name, check|
        problem = refused_by(check)
        if problem
          refusals += 1
          warn "refused: #{name}: #{problem}"
        else
          puts "ok: #{name}"
        end
      end
      refusals
    end
  end

  private

  # What a check has to say about the file, or nil where it held. A check that cannot answer at all says why, because a
  # file this check could not read is not a file it passed.
  def refused_by(check)
    check.call
  rescue RuntimeError => e
    e.message
  end

  # The file to check: the one the caller named, the one a fetch would have written and the caller already has in
  # `--from DIR`, or the one RubyGems serves.
  def served
    return @gem_file.expand_path if @gem_file
    return fetched(@from.expand_path) if @from

    output, status = gem('fetch', 'system', '--version', @version, '--quiet', :directory => @temporary)
    raise "gem fetch system --version #{@version} failed:\n#{output}" unless status.success?

    fetched(@temporary)
  end

  # The one gem in a directory a fetch wrote into, found rather than constructed: this script joining the gem's name and
  # version into a path would report on nothing the day a file is served under another name, and a directory holding
  # none, or several, is refused in the words of the fetch rather than by the check after it.
  def fetched(directory)
    files = directory.children.select { |child| child.extname == '.gem' }
    return files.first if files.one?

    raise "gem fetch system --version #{@version} found #{files.size} gems in #{directory}, not one"
  end

  # The gem command, run inside the interpreter that is already here: on Windows `gem` is a batch file, which a child
  # of a JRuby process cannot start, so RubyGems' own runner is asked the same arguments rather than a command being
  # looked up on the PATH.
  def gem(*arguments, directory:)
    Open3.capture2e(RbConfig.ruby, '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)', '--', *arguments,
                    :chdir => directory.to_s)
  end

  # Every check, in the order a reader meets it. The third installs the file, and the two after it ask the copy it
  # installed, so what they refuse is the served file rather than this checkout.
  def checks
    {
      'the file is the size the release states' => proc { size },
      'the file is the digest the release states' => proc { sha256 },
      'it installs outside a checkout, stating the version it publishes' => proc { install },
      'it answers the CPU count the host reports' => proc { host.count },
      'it answers the system the host reports' => proc { host.name }
    }
  end

  # A gem is padded to whole 512-byte blocks, so a file rebuilt from the same tree at another epoch is the same size,
  # and a substituted upload usually is not.
  def size
    actual = @file.size
    "it is #{actual} bytes" unless actual == @bytes
  end

  def sha256
    actual = Digest::SHA256.file(@file).hexdigest
    "it is sha256 #{actual}" unless actual == @digest
  end

  # Installed into a gem directory of its own, the copy a caller has must state the version this release publishes, so
  # a file served under one number and built from another fails here.
  def install
    @home = @temporary.join('gems')
    FileUtils.mkdir_p(@home)

    output, status = gem('install', '--install-dir', @home.to_s, '--no-document', @file.to_s, :directory => @temporary)
    return "gem install failed:\n#{output}" unless status.success?

    stated = asked('print System::VERSION')
    "it states #{stated.inspect}, not #{@version}" unless stated == @version
  end

  # The comparison the two answers are held to, made against the copy the third check installed.
  def host
    @host ||= HostComparison.new(->(program) { asked(program) })
  end

  # A child with nothing but the installed gem: no load path from this checkout, no Bundler, and a directory that holds
  # no file for a require to fall back on.
  def asked(program)
    environment = { 'GEM_HOME' => @home.to_s, 'GEM_PATH' => @home.to_s, 'RUBYOPT' => nil,
                    'BUNDLE_GEMFILE' => nil, 'LC_ALL' => 'C' }
    output, status = Open3.capture2e(environment, RbConfig.ruby, '-e', "require 'system'\n#{program}",
                                     :chdir => @temporary.to_s)
    raise "the installed gem could not be asked:\n#{output}" unless status.success?

    output.strip
  end

  # The figures the platform states about itself, beside the answers an installed copy of the gem gave, compared as
  # the suite compares a tree.
  class HostComparison
    # The call that asks the installed copy for what a program printed.
    def initialize(asks)
      @asks = asks
    end

    # The processors installed, which every UNIX states with a tool. A host whose tool this check cannot read refuses
    # rather than passing, because a figure nobody read is not a figure the release holds.
    def count
      theirs = platform_count[/\d+/]
      return 'this host states no count with a tool this check reads' if theirs.nil?

      mine = Integer(@asks.call('print System::CPU.count'))
      "#{mine} where the platform says #{theirs}" unless mine == Integer(theirs)
    end

    # The name the platform reports: `uname -s` names the kernel, and a host with no uname is Windows.
    def name
      theirs = platform_names
      mine = @asks.call('print System::OS.name')
      return "#{mine.inspect}, which is not a name" unless mine.match?(/\A\w+\z/)
      return if theirs.include?(mine)

      "#{mine} where the platform is #{theirs.join(' or ')}"
    end

    private

    # `nproc` without `--all` answers the affinity mask the process was started with, and Windows keeps its count in the
    # WMI properties, summed over sockets.
    def platform_count
      case RbConfig::CONFIG['host_os']
      when /linux/ then tool('nproc', '--all')
      when /darwin|bsd/ then tool('sysctl', '-n', 'hw.ncpu')
      else
        sum = '(Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum'
        tool('powershell', '-NoProfile', '-NonInteractive', '-Command', sum)
      end
    end

    # The names this kernel answers to, listed as the library names them. A Mac answers one rather than a pair: 0.1.3
    # read `Mac OS X` on a JVM and named it `:osx`, and the only Darwin host a release is checked on is macOS, so
    # `:darwin` there is the bare kernel this host is not, and a file that answers it is refused rather than passed.
    def platform_names
      case tool('uname', '-s')
      when 'Linux' then ['linux']
      when 'Darwin' then ['osx']
      when /\A(Free|Open|Net)BSD\z/ then ['bsd']
      when 'SunOS' then ['solaris']
      else [ENV['OS'] == 'Windows_NT' ? 'windows' : 'unknown']
      end
    end

    # A tool the platform ships, run without a shell and read under the C locale, as the suite's own comparison runs it.
    def tool(*command)
      IO.popen({ 'LC_ALL' => 'C' }, command, :err => File::NULL, &:read).to_s.strip
    rescue SystemCallError
      ''
    end
  end
end

# The value an option takes. An option given none, or followed by another option, is refused with one line naming it:
# a nil reaching `Integer` or `Pathname` answered a `TypeError` from the interpreter instead, and the usage guard below
# never spoke for those two, because the constructor raised before the loop had finished.
OPTIONS = '--version V, --digest SHA256, --bytes N, --gem-file PATH, --from DIR'

def take(arguments, option)
  value = arguments.shift
  return value unless value.nil? || value.start_with?('-')

  warn "published_gem: #{option} takes a value (#{OPTIONS})"
  exit 2
end

version = nil
digest = nil
bytes = nil
gem_file = nil
from = nil

arguments = ARGV.dup
until arguments.empty?
  case (argument = arguments.shift)
  when '--version' then version = take(arguments, argument)
  when '--digest' then digest = take(arguments, argument)
  when '--bytes' then bytes = Integer(take(arguments, argument))
  when '--gem-file' then gem_file = Pathname.new(take(arguments, argument))
  when '--from' then from = Pathname.new(take(arguments, argument))
  when '--help', '-h'
    puts 'usage: ruby script/published_gem.rb --version V --digest SHA256 --bytes N [--gem-file PATH | --from DIR]'
    exit 0
  else
    warn "published_gem: #{argument} is not an option (#{OPTIONS})"
    exit 2
  end
end

if version.nil? || digest.nil? || bytes.nil?
  warn 'usage: ruby script/published_gem.rb --version V --digest SHA256 --bytes N [--gem-file PATH | --from DIR]'
  exit 2
end

check = PublishedGem.new(:version => version, :digest => digest, :bytes => bytes, :gem_file => gem_file,
                         :from => from)

begin
  refused = check.run
rescue RuntimeError => e
  warn "refused: the served file: #{e.message}"
  exit 1
end

if refused.zero?
  puts "published: system #{version}"
  exit 0
end

exit 1
