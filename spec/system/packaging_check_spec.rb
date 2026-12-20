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
# one. The README's example is the other thing this check is for, and it was held by nothing: the tree's own example
# prints nothing, so a fence renamed, a heading gone or a block emptied all ran `ruby -e ''`, exited 0 and printed the
# sentence that says an example ran. Each of those READMEs is handed to the check here, and one whose example fails.
RSpec.describe 'the packaging check', :slow do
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
    gemspec.write(Plant.plant(gemspec.read, 's.files = tracked', "s.files = tracked - ['#{leaving_out}']"))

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

  # The README with the Usage section the example states, and the rest of it as this tree has it. The example the check
  # runs is the one thing in this tree a rewrite can lose without any file being wrong, so it is what the faults below
  # hold: the fence that says the block is ruby, the heading that says where to look, and the code inside it. The file
  # is read as UTF-8 because that is how the check reads it, where a C locale would hold these bytes as US-ASCII and
  # refuse to match the section at all.
  def usage_replaced(into, usage)
    everything_a_build_carries(into)
    readme = into.join('README.md')
    readme.write(readme.read(:encoding => Encoding::UTF_8).sub(/^## Usage$.*?(?=^## )/m, usage))
    into
  end

  # A Usage section stating the block the example hands the check, with the prose that follows it in this tree's README.
  def usage(block)
    "## Usage\n\n#{block}\n\nThe OS name is a Symbol.\n\n"
  end

  # A rewritten README refused before anything is built leaves one line and nothing else, which is what a lane reading a
  # red job reads: the file, what is wrong with it, and no stack.
  def refusals(output)
    output.lines.grep(/\S/)
  end

  # The fence is what says the block is ruby. Renamed, the pattern answers nothing, and before this check refused that
  # the block was run as an empty program: `ruby -e ''` exits 0, so a README stating no example passed.
  it 'refuses a Usage fence that no longer says ruby, where an empty program used to pass as the example' do
    Dir.mktmpdir('system-packaging') do |temporary|
      root = usage_replaced(Pathname.new(temporary).join('tree'),
                            usage("```text\nSystem::OS.name\n```"))
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(refusals(output).length).to eq(1)
      expect(output).to include('refused:', root.join('README.md').to_s, 'states no ruby example under ## Usage')
    end
  end

  # The heading is how the check finds the block. Gone, the pattern was called on `nil` and the check answered a
  # NoMethodError with a stack, which fails the job and says nothing about the README.
  it 'refuses a README with no Usage heading in one line, where the heading pattern was called on nothing' do
    Dir.mktmpdir('system-packaging') do |temporary|
      heading = "## How to use it\n\nEverything the library answers.\n\n"
      root = usage_replaced(Pathname.new(temporary).join('tree'), heading)
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(refusals(output).length).to eq(1)
      expect(output).to include('refused:', root.join('README.md').to_s, 'states no ## Usage heading')
    end
  end

  # A fence a rewrite emptied, and one it left holding comments where the calls were: the block is stated and the
  # program in it is nothing, which is the same silence one step further in, so both are refused in the same words
  # rather than run.
  it 'refuses a ruby example the README states but that holds no code' do
    Dir.mktmpdir('system-packaging') do |temporary|
      empty = usage_replaced(Pathname.new(temporary).join('empty'), usage("```ruby\n```"))
      comments = usage_replaced(Pathname.new(temporary).join('comments'),
                                usage("```ruby\n# System::OS.name\n# System::CPU.count\n```"))

      [empty, comments].each do |root|
        output, status = check(:root => root)

        expect(status).not_to be_success
        expect(refusals(output).length).to eq(1)
        expect(output).to include('refused:', root.join('README.md').to_s,
                                  'that holds no code, so there is nothing to run')
      end
    end
  end

  # What the check is for: this tree's README example is executed against the installed gem, so an example that fails
  # there fails the job. Nothing held this before, because the tree's own example prints nothing and a check that never
  # ran it printed the same sentence as one that did.
  it 'runs the example the README states, so an example that fails is refused with its own output' do
    skip 'this host has no gem command, which is what the check builds with' unless gem_command?

    Dir.mktmpdir('system-packaging') do |temporary|
      root = usage_replaced(Pathname.new(temporary).join('tree'),
                            usage("```ruby\nraise 'the example the README states failed'\n```"))
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output).to include('the example the README states failed')
    end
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

  # The second of the two parsers in `script/` with no rescue, so a mistyped option arrived as a Ruby backtrace and exit
  # 1: the check's own refusal and a fault in the check read the same in a job's log.
  it 'refuses an option it does not know with one sentence rather than a backtrace' do
    output, status = Open3.capture2e(RbConfig.ruby, repository.join('script', 'packaging_check.rb').to_s, '--bogus')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('packaging_check: invalid option: --bogus (--root DIR)')
    expect(output).not_to include('.rb:')
  end

  # An argument that is not an option was dropped in silence and the whole check ran, so the run answers a question
  # nobody asked and exits 0, which is what a pass looks like.
  it 'refuses an argument that is not one of its options, rather than running the check' do
    script = repository.join('script', 'packaging_check.rb').to_s

    output, status = Open3.capture2e(RbConfig.ruby, script, '/nonexistent-arg')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('packaging_check: /nonexistent-arg is not an option (--root DIR)')
    expect(output).not_to include('installed system.gem')

    output, status = Open3.capture2e(RbConfig.ruby, script, '--help')

    expect(status).to be_success, output
    expect(output).to include('usage: ruby script/packaging_check.rb')
  end
end
