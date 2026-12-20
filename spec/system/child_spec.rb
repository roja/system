# frozen_string_literal: true

require 'spec_helper'
require 'shellwords'

# Every child whose output states numbers runs under `LC_ALL=C`, because a tool that localises its output writes
# `{ 2,97 2,36 2,10 }` for a host under a comma-decimal locale, and the parsers read a decimal point. A child whose
# output names a path runs under `LC_ALL=C.UTF-8` instead, because a locale without the letters of a name writes a
# substitute for it.
RSpec.describe System::Helpers::Child do
  # A child that never answers on its own, which is what a wedged tool looks like from the parent.
  def never_answers
    [RbConfig.ruby, '-e', 'Kernel.loop { Kernel.sleep 1 }']
  end

  # Every example here states a read of what a child wrote, and JRuby on Windows cannot read one: it starts the child
  # and the pipe stays empty, whatever start it is given. The library refuses there and answers nil, so these state
  # the gap rather than asserting a read that cannot happen.
  before { skip 'this host cannot read what a child writes' unless ChildOutput.reads? }

  describe '.run' do
    it 'runs the child under LC_ALL=C, whatever locale the caller has' do
      output = described_class.run(RbConfig.ruby, '-e', 'print ENV.fetch("LC_ALL", "unset")')

      expect(output).to eq('C')
    end

    it 'answers nil for a program this host does not have' do
      expect(described_class.run('a-program-no-host-has')).to be_nil
    end

    # A mount on a stale network server makes `df` block for as long as the server is gone, and the caller is a web
    # request: a child that never answers has to be killed and refused rather than waited for.
    it 'refuses a child that outlives its deadline, and leaves nothing running' do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect { described_class.run(*never_answers, :deadline => 0.3) }
        .to raise_error(System::Helpers::Child::TimedOut, /within 0.3 seconds/)

      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 5
    end

    it 'answers a child that finishes inside its deadline' do
      expect(described_class.run(RbConfig.ruby, '-e', 'print 42', :deadline => 30)).to eq('42')
    end

    # The one host this module declines to answer on. JRuby on Windows keeps none of a child's redirects, so the pipe
    # reads empty and a tool that answered is read as a tool that printed nothing, and the library answers nil rather
    # than guessing. The examples above skip on that host, which is why nothing here could state it without standing in
    # for the interpreter.
    context 'on a host whose children cannot be read' do
      it 'answers nil on JRuby on Windows rather than a tool that printed nothing' do
        stub_const('JRUBY_VERSION', '9.4.5.0')
        allow(System::OS).to receive(:windows?).and_return(true)

        expect(described_class.run(RbConfig.ruby, '-e', 'print 42')).to be_nil
      end

      # The refusal is the host's, not the interpreter's. JRuby on Linux and on macOS delivers what a child writes, and
      # a refusal that covered every JRuby would answer nothing to every caller on two supported platforms.
      it 'reads what a child writes on JRuby where the host is not Windows' do
        stub_const('JRUBY_VERSION', '9.4.5.0')
        allow(System::OS).to receive(:windows?).and_return(false)

        expect(described_class.run(RbConfig.ruby, '-e', 'print 42')).to eq('42')
      end

      # And it is the interpreter's, not Windows': MRI on Windows delivers what a child writes, so the same host with
      # the other interpreter answers a read.
      it 'reads what a child writes on Windows where the interpreter is not JRuby' do
        hide_const('JRUBY_VERSION')
        allow(System::OS).to receive(:windows?).and_return(true)

        expect(described_class.run(RbConfig.ruby, '-e', 'print 42')).to eq('42')
      end
    end
  end

  describe '.run_bytes' do
    # A path is bytes, and the process's own encoding need not be the one they are in.
    it 'answers the bytes the child printed, tagged binary' do
      output = described_class.run_bytes(RbConfig.ruby, '-e', 'print "caf\xC3\xA9"')

      expect(output.encoding).to eq(Encoding::BINARY)
      expect(output.bytes.last(2)).to eq([0xC3, 0xA9])
    end

    # A path is written in whatever locale the child runs under, and a tool cannot print a name its locale has no
    # letters for: under `LANG=C` macOS prints `/Volumes/Donne?es` for a volume the user named `Données`. UTF-8 is the
    # one locale every supported host has that can write any name, so a tool whose output names paths runs under it.
    it 'runs the child under a UTF-8 locale, whatever locale the caller has' do
      output = described_class.run_bytes(RbConfig.ruby, '-e', 'print ENV.fetch("LC_ALL", "unset")')

      expect(output).to eq('C.UTF-8')
    end

    it 'refuses a child that outlives its deadline' do
      expect { described_class.run_bytes(*never_answers, :deadline => 0.2) }
        .to raise_error(System::Helpers::Child::TimedOut)
    end
  end

  describe 'the route an interpreter without `Process.spawn` takes' do
    # The shell route runs a tool through `sh`, which is a POSIX host's, so a host without one states that gap rather
    # than asserting a read it cannot make.
    before { skip 'only a POSIX host has the shell this route runs' unless System::OS.unix? }

    it 'reads what a tool run through the shell wrote' do
      output = described_class.send(:popen_capture, { 'LC_ALL' => 'C' }, ['df', '-P'], 10)

      expect(output.lines.first).to include('Filesystem')
      expect(output.lines.length).to be > 2
    end

    # An argument the shell would split, read back as one word: the quoting is the route's own, since nothing but the
    # shell splits these.
    it 'passes an argument holding a space through as one word' do
      output = described_class.send(:popen_capture, {}, ['printf', '%s', 'one two'], 10)

      expect(output).to eq('one two')
    end

    it 'refuses a tool that overruns, saying it was left to end on its own', :slow do
      expect { described_class.send(:popen_capture, {}, ['sh', '-c', 'sleep 5'], 0.2) }
        .to raise_error(System::Helpers::Child::TimedOut, /left to end on its own/)
    end
  end

  # The route quotes every argument because a shell is what splits them, and the examples above read that through one
  # host's shell. What the shell reads back is checked here without a shell to run it in, so the rule is held on every
  # host: `Shellwords` splits a command line the way a POSIX shell does, and an argument that lost its quoting comes
  # back as two words, or as one word with a quote in it that was never there.
  describe 'the quoting the shell route applies' do
    it 'hands the shell back every argument it was given, one word each' do
      arguments = ['one two', "it's", '', 'plain', 'a "quoted" pair', '$HOME']

      expect(Shellwords.split(described_class.send(:quoted, arguments))).to eq(arguments)
    end

    # The shell a host starts a command through is not always a POSIX one: `cmd` reads a single quote as a character,
    # so the first quoted argument reaches it as `''C:'` and nothing it names is run. That is what the Windows runners
    # show, and the route answers nothing there rather than the error line the shell writes, which a parser would read
    # as a tool that printed something.
    it 'answers nothing where the shell is cmd, rather than a command it mangles' do
      skip 'only a Windows host starts its children through cmd' unless System::OS.windows?

      expect(described_class.send(:popen_capture, {}, [RbConfig.ruby, '-e', 'print 42'], 30)).to be_nil
    end

    # The same refusal on a host that is not Windows, since the host this states runs the suite once a pull request and
    # the others would wait for one to be that host.
    it 'answers nothing for a Windows host, whatever host this is' do
      allow(System::OS).to receive(:windows?).and_return(true)

      expect(described_class.send(:popen_capture, {}, ['printf', '%s', 'one two'], 10)).to be_nil
    end
  end
end
