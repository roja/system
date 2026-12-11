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
platform = "#{`uname -m`.strip}-linux-gnu"

arguments = ARGV.dup
until arguments.empty?
  case (argument = arguments.shift)
  when '--dir' then dir = Pathname.new(arguments.shift.to_s).expand_path
  when '--platform' then platform = arguments.shift
  when '--help', '-h'
    puts 'usage: ruby script/build_mruby.rb [--dir DIR] [--platform STRING]'
    exit 0
  else
    warn "build_mruby: #{argument} is not an option (--dir, --platform)"
    exit 2
  end
end

# A directory that already holds a clone is rebuilt rather than fetched again: a second run is a rebuild, and the
# release it holds is the one the first run put there. The project is fetched by name rather than by address, which is
# what `gh` is for; it is on every runner and on a maintainer's host, and a name is what this file needs to say.
if dir.join('.git').directory?
  warn "build_mruby: #{dir} already holds a clone, so it is rebuilt rather than fetched again"
elsif !system('gh', 'repo', 'clone', MRUBY_PROJECT, dir.to_s, '--', '--branch', MRUBY_RELEASE, '--depth', '1')
  warn "build_mruby: mruby #{MRUBY_RELEASE} could not be fetched into #{dir}"
  exit 2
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
