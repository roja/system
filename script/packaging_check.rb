# frozen_string_literal: true

# Builds the gem, installs it into an empty gem directory, and runs the README's example against the installed gem from
# outside this tree. A file left out of the gemspec, or a `require` that only works from the checkout, fails here.
#
#   ruby script/packaging_check.rb             # this tree
#   ruby script/packaging_check.rb --root DIR  # the tree in DIR, which is how a fault is shown to it
#
# A check is worth what the faults it refuses are worth, and the fault it exists for is a gem that leaves a file out, so
# it takes another root: a copy of the tree whose gemspec lists one file fewer is refused, where a checkout it could
# only be pointed at was a tree nothing could be wrong with. The README is the other half: a rewrite that loses its
# example leaves an empty program, and `ruby -e ''` exits 0, so a README the check can take no example from is refused
# rather than run.

require 'fileutils'
require 'open3'
require 'optparse'
require 'pathname'
require 'tmpdir'

options = { :root => Pathname.new(__dir__).join('..').expand_path }

# A mistyped option arrived as a Ruby backtrace naming this file's own line and exited 1, the shape of a fault in the
# check rather than of its refusal: every other check in `script/` prints one sentence and exits 2.
begin
  OptionParser.new do |parser|
    parser.banner = 'usage: ruby script/packaging_check.rb [--root DIR]'
    parser.on('--root DIR', 'the tree to build and install, which defaults to the one this script is in') do |directory|
      options[:root] = Pathname.new(directory).expand_path
    end
  end.parse!
rescue OptionParser::ParseError => e
  warn "packaging_check: #{e.message} (--root DIR)"
  exit 2
end

# An argument the parser did not take was dropped and the whole check ran, exiting 0: the run answers a question nobody
# asked, and what it prints is what its pass prints.
unless ARGV.empty?
  warn "packaging_check: #{ARGV.first} is not an option (--root DIR)"
  exit 2
end

ROOT = options[:root]

def run(command, directory: ROOT, env: {})
  output, status = Open3.capture2e(env, *command, :chdir => directory.to_s)
  raise "#{command.join(' ')} failed:\n#{output}" unless status.success?

  output
end

# The ruby block under Usage, which is the example a caller copies out, and the one thing here a rewrite can lose
# without any file being wrong. Each route that leaves nothing to run is refused instead of run: an empty program exits
# 0, so a README stating no example would pass this check and its last sentence would claim one was run.
def readme_example
  path = ROOT.join('README.md')
  readme = File.read(path, :encoding => Encoding::UTF_8)
  section = readme[/^## Usage$(.*)\z/m, 1]
  abort "refused: #{path} states no ## Usage heading, so there is no example to run" if section.nil?

  example = section[/^```ruby\n(.*?)^```/m, 1]
  abort "refused: #{path} states no ruby example under ## Usage, so there is nothing to run" if example.nil?
  abort "refused: #{path} states a ruby example under ## Usage that holds no code, so there is nothing to run" if
    example.lines.none? { |line| line.strip != '' && !line.strip.start_with?('#') }

  example
end

# Read before the build, so a README that states no example is refused in a line rather than after a gem is built and
# installed to answer a question that was already settled.
EXAMPLE = readme_example

Dir.mktmpdir('system-packaging') do |temporary|
  build = Pathname.new(temporary).join('build')
  installed = Pathname.new(temporary).join('gems')
  FileUtils.mkdir_p([build, installed])

  # The build runs in this tree, so the gemspec's own file list is the one a release would carry, and writes outside
  # it so the artefact never lands in the checkout.
  artefact = build.join('system.gem')
  run(['gem', 'build', 'system.gemspec', '--output', artefact.to_s])

  run(['gem', 'install', '--install-dir', installed.to_s, '--no-document', artefact.to_s], :directory => temporary)

  environment = { 'GEM_HOME' => installed.to_s, 'GEM_PATH' => installed.to_s, 'RUBYOPT' => nil,
                  'BUNDLE_GEMFILE' => nil }
  outside = Pathname.new(temporary)

  answers = run([RbConfig.ruby, '-e', <<~RUBY], :directory => outside, :env => environment)
    require 'system'
    abort 'the installed gem answered no version' unless System::VERSION.is_a?(String) && !System::VERSION.empty?
    abort 'the installed gem named no operating system' unless System::OS.name.is_a?(Symbol)
    abort 'the installed gem counted no CPUs' unless System::CPU.count.is_a?(Integer) && System::CPU.count.positive?
    print System::VERSION
  RUBY

  printed = run([RbConfig.ruby, '-e', EXAMPLE], :directory => outside, :env => environment)

  puts "installed #{artefact.basename} into an empty gem directory, answered version #{answers.strip}, and ran the "
  puts 'README example against it'
  puts printed unless printed.empty?
end
