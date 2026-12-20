# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# The build fetches mruby with `gh`, and that fetch was the one step whose answer this file left in the terminal that
# started it: the command wrote straight out, and the sentence that followed named the step and nothing about why it
# failed. A job reading the sentence out of a log therefore had to search the log beside it, which is how a missing
# token cost a run of twenty-six jobs on 11 Dec 2026. Both examples below make the fetch fail without asking anything of
# the network, and neither needs mruby: one starts a command that fails and says why, and the other runs where no `gh`
# can be found at all.
RSpec.describe 'the mruby build', :slow do
  def script
    Pathname.new(__dir__).join('..', '..', 'script', 'build_mruby.rb').expand_path.to_s
  end

  # The build, run the way a job runs it: a child, given the directory to fetch into and the platform to state, so no
  # tool is read for a host fact, on a search path this example builds rather than the one the suite inherits. It runs
  # in the directory the example made, so what a file writes where it stands lands there and a mistyped command line
  # cannot fill this checkout instead. Whatever an example adds goes after those, as a command line a person could type.
  def build(directory, search, *extra)
    Open3.capture2e({ 'PATH' => search }, RbConfig.ruby, script, '--dir', File.join(directory, 'mruby'),
                    '--platform', 'x86_64-linux-gnu', *extra, :chdir => directory)
  end

  # The search path this host gives its own tools, with every directory holding a `gh` taken out. The interpreter is
  # started through a launcher of its own on a JVM, and that launcher needs the rest of the path to start at all, so
  # the command is made unfindable rather than the path emptied.
  def search
    ENV.fetch('PATH', '').split(File::PATH_SEPARATOR).reject { |directory| gh?(directory) }
       .join(File::PATH_SEPARATOR)
  end

  # A directory holding the command under any name a platform starts it by.
  def gh?(directory)
    directory = '.' if directory.empty?
    names = System::OS.windows? ? %w[gh gh.exe gh.bat gh.cmd] : ['gh']
    names.any? { |name| File.file?(File.join(directory, name)) }
  end

  # The sentence, rather than the output around it: a command's own words reach the output whether or not the sentence
  # carries them, which is how the fault went unnoticed for a run, so the expectation is on the line this file writes
  # instead of on the whole of what came out.
  def refusal(output)
    output.lines.find { |line| line.start_with?('build_mruby:') }
  end

  # What the failing `gh` says, written once so the stub and the expectation cannot drift apart.
  def said
    'gh: no token on this host'
  end

  it 'answers what the fetch said, rather than only naming the step that failed' do
    # A stub the platform starts by name is a shell file with its execute bit, which is what a UNIX starts and what
    # this suite writes: Windows resolves a bare name through its own extension list, so the example below is the one
    # that covers a Windows runner.
    skip 'the stub this example writes is a shell file, which Windows does not start by a bare name' if
      System::OS.windows?

    Dir.mktmpdir('build-mruby') do |directory|
      stub = File.join(directory, 'gh')
      File.write(stub, "#!/bin/sh\necho '#{said}' >&2\nexit 1\n")
      File.chmod(0o755, stub)

      output, status = build(directory, [directory, search].join(File::PATH_SEPARATOR))

      # The output is the message, so a host that answers another status says why rather than only that it did.
      expect(status.exitstatus).to eq(2), output
      expect(refusal(output)).to include('could not be fetched').and include(said)
    end
  end

  # The other side of the same refusal, and the one every platform reaches: a search path holding no `gh` at all. The
  # command is one the host cannot start, and it says so in a shape of its own, which is the fault this issue closed: a
  # raise reached the caller as a backtrace where the sentence should have answered. So the sentence is this file's,
  # with whatever the platform said beside it, and the example requires both.
  it 'answers that the host has no gh to run, rather than raising or saying nothing' do
    Dir.mktmpdir('build-mruby') do |directory|
      output, status = build(directory, search)

      expect(status.exitstatus).to eq(2), output
      expect(refusal(output)).to include('could not be fetched').and include('gh is not a command this host runs')
    end
  end

  # An option named without a value was the one malformed command line this file accepted, and its two sides are
  # different faults: `--platform` there names this host rather than the caller's string, and `--dir` names the
  # directory the caller is standing in, which a build then filled with a cloned tree. So both are asked, in a directory
  # this example can look at afterwards, on a search path holding no `gh` so that a run which got past the refusal fails
  # without a network instead of cloning something.
  it 'refuses an option that names no value, rather than reading the directory it is standing in' do
    Dir.mktmpdir('build-mruby') do |directory|
      %w[--dir --platform].each do |option|
        output, status = build(directory, search, option)

        expect(status.exitstatus).to eq(2), output
        expect(refusal(output)).to include(option).and include('needs a value')
      end

      expect(Dir.children(directory)).to be_empty
    end
  end
end
