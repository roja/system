# frozen_string_literal: true

require 'spec_helper'

# The captured answers live in spec/fixtures/uptime: `proc_uptime_linux.txt` is the first line of `/proc/uptime` on
# this host, `sysctl_kern_boottime.txt` is the shape `sysctl -n kern.boottime` prints on macOS, and
# `windows_uptime_seconds.txt` is the seconds-since-boot the Windows operating system class carries.
RSpec.describe System::Uptime do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'uptime', name).read
  end

  describe '.seconds' do
    # The one call a caller makes without arguments, on the host it really runs on.
    it 'reports the seconds since boot as a positive Integer' do
      expect(described_class.seconds).to be_a(Integer).and be > 0
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # /proc/uptime prints the seconds and then the idle seconds, and only the first field is the uptime.
      it 'reads the first field of /proc/uptime and answers whole seconds' do
        present(:proc_uptime => fixture('proc_uptime_linux.txt'),
                :sysctl_boottime => fixture('sysctl_kern_boottime.txt'))

        expect(described_class.seconds).to eq(13_017)
      end

      # macOS reports when the host booted rather than how long it has been up, so the answer is the distance from
      # then to now.
      it 'counts from the boot time sysctl reports on macOS' do
        present(:sysctl_boottime => fixture('sysctl_kern_boottime.txt'))

        expect(described_class.seconds).to be_within(2).of(Time.now.to_i - 1_764_930_000)
      end

      it 'reads the seconds since boot the Windows memory class carries, without asking for sysctl' do
        adapter = present(:unix => false, :windows_uptime => fixture('windows_uptime_seconds.txt'))

        expect(described_class.seconds).to eq(86_400)
        expect(adapter.asked).to_not include(:sysctl_boottime)
      end

      # A clock that reads a boot time in the future gives a negative uptime, which is not an answer.
      it 'answers nil rather than a negative number when the boot time is ahead of the clock' do
        present(:sysctl_boottime => "{ sec = #{Time.now.to_i + 600}, usec = 0 } Fri Dec  5 10:20:00 2025\n")

        expect(described_class.seconds).to be_nil
      end

      it 'answers nil when no path on this host can answer' do
        present

        expect(described_class.seconds).to be_nil
      end
    end
  end
end
