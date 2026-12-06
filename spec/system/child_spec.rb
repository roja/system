# frozen_string_literal: true

require 'spec_helper'

# Every child whose output states numbers runs under `LC_ALL=C`, because a tool that localises its output writes
# `{ 2,97 2,36 2,10 }` for a host under a comma-decimal locale, and the parsers read a decimal point.
RSpec.describe System::Helpers::Child do
  describe '.run' do
    it 'runs the child under LC_ALL=C, whatever locale the caller has' do
      output = described_class.run(RbConfig.ruby, '-e', 'print ENV.fetch("LC_ALL", "unset")')

      expect(output).to eq('C')
    end

    it 'answers nil for a program this host does not have' do
      expect(described_class.run('a-program-no-host-has')).to be_nil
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
  end
end
