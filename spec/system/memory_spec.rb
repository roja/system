# frozen_string_literal: true

require 'spec_helper'

# The recorded answers live in spec/fixtures/memory: `proc_meminfo_linux.txt` is the `/proc/meminfo` of a 48 GiB Linux
# host, `sysctl_hw_memsize.txt` holds what `sysctl -n hw.memsize` prints on a 16 GiB macOS host, and
# `windows_operating_system.txt` the two properties the Windows operating system class reports, in kilobytes.
RSpec.describe System::Memory do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'memory', name).read
  end

  describe '.total_bytes' do
    # Callers divide by the total (a ratio of what is used, a percentage), so it has to be a positive Integer of bytes
    # rather than a zero or a string on any host the suite runs on.
    it 'reports the installed memory as a positive Integer of bytes' do
      expect(described_class.total_bytes).to be_a(Integer).and be > 0
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # /proc/meminfo states kilobytes, and a caller reads bytes, so the multiply is the part that has to be pinned.
      it 'reads MemTotal from /proc/meminfo and answers bytes' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'),
                :sysctl_memsize => fixture('sysctl_hw_memsize.txt'))

        expect(described_class.total_bytes).to eq(50_331_648 * 1024)
      end

      it 'reads hw.memsize on a macOS host, which has no /proc/meminfo' do
        present(:sysctl_memsize => fixture('sysctl_hw_memsize.txt'))

        expect(described_class.total_bytes).to eq(17_179_869_184)
      end

      # Windows has no sysctl, so its own memory class answers, and nothing starts a `sysctl` there.
      it 'reads the Windows memory properties, without asking for sysctl' do
        adapter = present(:unix => false, :windows_memory => fixture('windows_operating_system.txt'))

        expect(described_class.total_bytes).to eq(16_777_216 * 1024)
        expect(adapter.asked).to_not include(:sysctl_memsize)
      end

      # A total no path can answer raises and names what was tried, rather than answering zero.
      it 'raises UnknownTotal naming every path it tried when nothing answers' do
        present
        paths = ['/proc/meminfo', 'sysctl -n hw.memsize', 'Win32_OperatingSystem']

        expect { described_class.total_bytes }.to raise_error(System::Memory::UnknownTotal) do |error|
          expect(paths.reject { |path| error.message.include?(path) }).to be_empty
        end
      end
    end
  end

  describe '.available_bytes' do
    # A number a caller formats or compares, so it answers a plausible figure wherever the host states one, and nil
    # on the host whose memory source carries only the installed total.
    it 'reports the memory still available as a positive Integer of bytes' do
      if System::OS.linux? || System::OS.windows?
        expect(described_class.available_bytes).to be_a(Integer).and be > 0
      else
        expect(described_class.available_bytes).to be_nil
      end
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      it 'reads MemAvailable from /proc/meminfo, not MemFree, and answers bytes' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'))

        expect(described_class.available_bytes).to eq(49_937_052 * 1024)
      end

      # MemAvailable arrived in Linux 3.14 and MemFree is a different, much smaller figure: answering it here would be
      # the guessed number ladder 2c rules out.
      it 'answers nil on a kernel that predates MemAvailable' do
        present(:proc_meminfo => "MemTotal:       50331648 kB\nMemFree:        49647324 kB\n")

        expect(described_class.available_bytes).to be_nil
      end

      # `hw.memsize` is the installed total and says nothing about what is available, which macOS answers only by
      # reading its page statistics; until that has a parser, nil and a named reason beat a made-up figure.
      it 'answers nil on macOS, whose memory source carries only the total' do
        present(:sysctl_memsize => fixture('sysctl_hw_memsize.txt'))

        expect(described_class.available_bytes).to be_nil
      end

      it 'reads the free memory Windows reports and answers bytes' do
        present(:unix => false, :windows_memory => fixture('windows_operating_system.txt'))

        expect(described_class.available_bytes).to eq(8_388_608 * 1024)
      end
    end
  end
end
