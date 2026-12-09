# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# The packaging check is what proves the gem carries what it says it carries: it builds the gem, installs it into an
# empty gem directory, and runs the README's Usage example against it from outside the tree. A check is worth what the
# faults it refuses are worth, and this one could be shown none until it could be pointed at a tree other than the
# checkout it sits in. The example here hands it a copy of this tree whose gemspec leaves one library file out, which is
# the shape a build has actually shipped: a tree holding `lib/` gave the gem 19 files with a git checkout and 18 without
# one.
RSpec.describe 'the packaging check' do
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check in this tree, run against a tree of the example's choosing: its own, or a copy holding a known fault. Its
  # output is put through the replacement the library makes to a name it answers, because the gem's own build and
  # install write in the job's codepage on Windows, and a String holding those bytes raises when it is compared.
  def check(root: nil)
    arguments = [repository.join('script', 'packaging_check.rb').to_s]
    arguments += ['--root', root.to_s] unless root.nil?

    output, status = Open3.capture2e(RbConfig.ruby, *arguments)
    [output.dup.force_encoding(Encoding::UTF_8).scrub, status]
  end

  # A copy of this tree rather than a fixture of the example's own, because the check reads a version, an OS name and a
  # CPU count off what it installed, and only this library answers those. Everything a build carries is copied. The
  # fault goes into the gemspec's file list rather than into the tree, so the copy is whole and only the gem is not.
  def copy(into, leaving_out:)
    everything_a_build_carries(into)

    gemspec = into.join('system.gemspec')
    gemspec.write(gemspec.read.sub('s.files = tracked', "s.files = tracked - ['#{leaving_out}']"))

    into
  end

  # The files a build carries, written into `into` at the same paths.
  def everything_a_build_carries(into)
    Dir.glob('{lib/**/*,LICENSE,README.md,system.gemspec}', :base => repository.to_s)
       .select { |name| repository.join(name).file? }
       .each do |name|
      FileUtils.mkdir_p(into.join(File.dirname(name)))
      FileUtils.cp(repository.join(name), into.join(name))
    end
  end

  # Whether this host can run the check at all: it builds with `gem`, and a JVM on Windows has no command by that name
  # for the script to start, so the job that runs this suite there fails on the shell rather than on the fault. A JVM
  # reports a program it cannot start as its own exception rather than as the `Errno` the rest of this suite watches
  # for, so the probe answers on the failure and not on its class.
  def gem_command?
    _output, status = Open3.capture2e('gem', '--version')

    status.success?
  rescue StandardError
    false
  end

  # `System::Memory` is registered for a read on first naming, so a gem without it requires cleanly and fails at the
  # example's first memory call: the fault a caller meets is a file the gem does not carry, named as a load failure.
  it 'refuses a gem whose file list leaves out a library file the README example calls' do
    skip 'this host has no gem command, which is what the check builds with' unless gem_command?

    Dir.mktmpdir('system-packaging') do |temporary|
      root = copy(Pathname.new(temporary).join('tree'), :leaving_out => 'lib/system/memory.rb')
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output).to include('system/memory')
    end
  end
end
