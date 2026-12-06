# frozen_string_literal: true

# Builds the gem, installs it into an empty gem directory, and runs the README's example against the installed gem from
# outside this tree. A file left out of the gemspec, or a `require` that only works from the checkout, fails here.
#
#   ruby script/packaging_check.rb

require 'fileutils'
require 'open3'
require 'pathname'
require 'tmpdir'

ROOT = Pathname.new(__dir__).join('..').expand_path

def run(command, directory: ROOT, env: {})
  output, status = Open3.capture2e(env, *command, :chdir => directory.to_s)
  raise "#{command.join(' ')} failed:\n#{output}" unless status.success?

  output
end

# The ruby block under Usage, which is the example a caller copies out.
def readme_example
  readme = File.read(ROOT.join('README.md'), :encoding => Encoding::UTF_8)
  readme[/^## Usage$(.*)\z/m, 1][/^```ruby\n(.*?)^```/m, 1]
end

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

  example = run([RbConfig.ruby, '-e', readme_example], :directory => outside, :env => environment)

  puts "installed #{artefact.basename} into an empty gem directory, answered version #{answers.strip}, and ran the "
  puts 'README example against it'
  puts example unless example.empty?
end
