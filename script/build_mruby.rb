# frozen_string_literal: true

# Builds mruby with this library embedded, which is the only way to ask an interpreter that has no loader whether the
# library answers at all. The mruby release is pinned here rather than in a workflow step, so the same revision builds
# wherever this is read, and the platform string the build states is an argument rather than something the interpreter
# works out for itself, since mruby has nothing to work it out with.
#
#   ruby script/build_mruby.rb                                  # into /tmp/mruby-system, for this host
#   ruby script/build_mruby.rb --dir DIR --platform STRING      # named, which is what a job does
#
# It prints the path of the binary, which is what the reader is for.

require 'fileutils'
require 'open3'
require 'pathname'
require 'tmpdir'

# The release this builds, which is the one the readings were taken on, and the project it comes from.
MRUBY_RELEASE = '4.1.0'
MRUBY_PROJECT = 'mruby/mruby'

root = Pathname.new(__dir__).join('..').expand_path
dir = Pathname.new(File.join(Dir.tmpdir, 'mruby-system'))
platform = nil

# The value that follows an option. One that is absent is refused by name, and an empty one is the same fault, since a
# shell hands both over as nothing: `--dir` there would name the directory the caller is standing in, which a build
# would then fill with a cloned tree, so the command line is refused rather than guessed at.
def value_after(option, arguments)
  value = arguments.shift.to_s
  return value unless value.empty?

  warn "build_mruby: #{option} needs a value after it"
  exit 2
end

arguments = ARGV.dup
until arguments.empty?
  case (argument = arguments.shift)
  when '--dir'
    value = value_after(argument, arguments)
    dir = Pathname.new(value).expand_path
  when '--platform' then platform = value_after(argument, arguments)
  when '--help', '-h'
    puts 'usage: ruby script/build_mruby.rb [--dir DIR] [--platform STRING]'
    exit 0
  else
    warn "build_mruby: #{argument} is not an option (--dir, --platform)"
    exit 2
  end
end

# A caller that names the platform needs no tool to read one, which is what a host without `uname` is left with: the
# default is this host, asked for only where nothing named it. The form is the machine, the platform, and the C library
# where the platform names one, so Linux names its C library and macOS names nothing, and neither carries the kernel
# version a Mac's own interpreter adds to the same string.
platform ||= begin
  suffix = `uname -s`.strip.casecmp?('darwin') ? 'darwin' : 'linux-gnu'
  "#{`uname -m`.strip}-#{suffix}"
end

# A directory that already holds a clone is rebuilt rather than fetched again: a second run is a rebuild, and the
# release it holds is the one the first run put there. The project is fetched by name rather than by address, which is
# what `gh` is for; it is on every runner and on a maintainer's host, and a name is what this file needs to say.
#
# The fetch is read rather than handed to the terminal. A refusal is read by whoever finds the sentence in a log, and a
# command started with `system` writes its answer somewhere else, so what it said goes in the sentence: the first three
# lines, which is where a tool puts a fault. A host without the command is the same refusal, since a spawn that cannot
# find `gh` raises where `system` answered false.
if dir.join('.git').directory?
  warn "build_mruby: #{dir} already holds a clone, so it is rebuilt rather than fetched again"
else
  output, status = begin
    Open3.capture2e('gh', 'repo', 'clone', MRUBY_PROJECT, dir.to_s, '--', '--branch', MRUBY_RELEASE, '--depth', '1')
  rescue StandardError => e
    # A host whose spawner raises rather than answering false, which is what a command it cannot start does on a JVM.
    # The sentence states the fault in this file's words and carries the platform's own message beside it, since the
    # exception class and its text are how that platform says a command was not found.
    ["gh is not a command this host runs (#{e.message})", nil]
  end

  # What the command said, or what its silence says: a command a host could not start was answered above, so a plain
  # failure here is one that ran, and it was ended by a status or by a signal that states no status at all.
  said = output.to_s.lines.map(&:strip).reject(&:empty?).first(3).join(' ')
  said = "gh exited #{status.exitstatus} and said nothing" if said.empty? && status.exitstatus
  said = "gh was ended by signal #{status.termsig} and said nothing" if said.empty?

  unless status&.success?
    warn "build_mruby: mruby #{MRUBY_RELEASE} could not be fetched into #{dir}: #{said}"
    exit 2
  end
end

# The platform string goes into a header rather than onto the compiler's command line: a value with dashes and dots in
# it has to survive quoting to arrive as a string literal, and a file it is written into has no quoting to survive.
# A build that writes no header defines no constant, and the library answers nil rather than a guess.
FileUtils.mkdir_p(dir.join('config'))
File.write(dir.join('config', 'mrb_system_platform.h'), %(#define MRB_SYSTEM_PLATFORM "#{platform}"\n))
File.write(dir.join('config', 'system.rb'), <<~CONFIG)
  MRuby::Build.new('host') do |conf|
    conf.toolchain :gcc
    conf.gembox 'default'
    conf.cc.include_paths << #{dir.join('config').to_s.inspect}
    conf.gem :gemdir => #{root.to_s.inspect}
  end
CONFIG

output, status = Open3.capture2e({ 'MRUBY_CONFIG' => dir.join('config', 'system.rb').to_s },
                                 'make', '-j4', :chdir => dir.to_s)
unless status.success?
  warn "build_mruby: the build failed in #{dir}:\n#{output}"
  exit 2
end

binary = dir.join('build', 'host', 'bin', 'mruby')
unless binary.exist?
  warn "build_mruby: the build answered success in #{dir} and left no #{binary}"
  exit 2
end

puts binary
