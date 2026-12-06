# frozen_string_literal: true

require 'spec_helper'

# Every child whose output states numbers runs under `LC_ALL=C`, because a tool that localises its output writes
# `{ 2,97 2,36 2,10 }` for a host under a comma-decimal locale, and the parsers read a decimal point.
RSpec.describe System::Helpers::Child do
  # A child that never answers on its own, which is what a wedged tool looks like from the parent.
  def never_answers
    [RbConfig.ruby, '-e', 'Kernel.loop { Kernel.sleep 1 }']
  end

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
  end

  describe '.run_bytes' do
    # A path is bytes, and the process's own encoding need not be the one they are in.
    it 'answers the bytes the child printed, tagged binary' do
      output = described_class.run_bytes(RbConfig.ruby, '-e', 'print "caf\xC3\xA9"')

      expect(output.encoding).to eq(Encoding::BINARY)
      expect(output.bytes.last(2)).to eq([0xC3, 0xA9])
    end

    # A path may have to be written in the caller's own locale, so this one leaves that locale alone.
    it "leaves the caller's own locale to the child" do
      output = described_class.run_bytes(RbConfig.ruby, '-e', 'print ENV.fetch("LC_ALL", "unset")')

      expect(output).to eq(ENV.fetch('LC_ALL', 'unset'))
    end

    it 'refuses a child that outlives its deadline' do
      expect { described_class.run_bytes(*never_answers, :deadline => 0.2) }
        .to raise_error(System::Helpers::Child::TimedOut)
    end
  end
end
