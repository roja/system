# frozen_string_literal: true

require 'spec_helper'

# The captured answers live in spec/fixtures/uptime: `proc_uptime_linux.txt` is the first line of `/proc/uptime` on
# this host, `sysctl_kern_boottime.txt` is the shape `sysctl -n kern.boottime` prints on macOS, and
# `windows_boot_filetime.txt` is the last boot the Windows operating system class states, as the FILETIME it reports.
FILETIME_EPOCH = 11_644_473_600
RSpec.describe System::Uptime do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'uptime', name).read
  end

  # The FILETIME Windows reports for a moment, which counts 100-nanosecond intervals from 1601.
  def filetime(epoch)
    "#{(epoch + FILETIME_EPOCH) * 10_000_000}\n"
  end

  describe '.seconds' do
    # The one call a caller makes without arguments, on the host it really runs on. A host whose interpreter overruns
    # the deadline the Windows query runs under answers nothing and raises, which is the host rather than this call, so
    # it is named and skipped where the tool went quiet. Nothing is lost by that: `child_spec` is what proves the
    # deadline fires, `script/tool_timings.rb` is what measures the tail, and the fixtures below prove this path.
    it 'reports the seconds since boot as a positive Integer' do
      skip 'this host cannot read what a child writes' unless ChildOutput.reads?

      seconds = begin
        described_class.seconds
      rescue System::Helpers::Child::TimedOut => e
        skip "the platform tool did not answer within its deadline: #{e.message}"
      end

      expect(seconds).to be_a(Integer).and be > 0
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # /proc/uptime prints the seconds and then the idle seconds, and only the first field is the uptime. The two
      # differ in a real capture, which is what makes reading the right one a test.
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

      # OpenBSD and NetBSD state the boot time as plain seconds since the epoch, with no structure around them, and
      # macOS's shape is the only one the parse accepted, so those two hosts answered nil.
      it 'counts from a boot time stated as plain epoch seconds' do
        present(:sysctl_boottime => "1764930000\n")

        expect(described_class.seconds).to be_within(2).of(Time.now.to_i - 1_764_930_000)
      end

      it 'counts from the boot moment the Windows operating system class states, without asking for sysctl' do
        adapter = present(:unix => false, :windows_boot_time => filetime(1_764_930_000))

        expect(described_class.seconds).to be_within(2).of(Time.now.to_i - 1_764_930_000)
        expect(adapter.asked).not_to include(:sysctl_boottime)
      end

      # The boot moment is fixed, and every reading on Windows used to start a new PowerShell to state it and then
      # subtract the clock, so the call cost about a second and answered the same thing each time.
      it 'reads the Windows boot moment once, however many times it is asked' do
        adapter = present(:unix => false, :windows_boot_time => filetime(1_764_930_000))

        3.times { described_class.seconds }

        expect(adapter.asked.count(:windows_boot_time)).to eq(1)
      end

      # Real PowerShell output ends its line with CRLF, which is not part of the number.
      it 'reads an answer that ends with CRLF' do
        present(:unix => false, :windows_boot_time => Plant.plant(filetime(1_764_930_000), "\n", "\r\n"))

        expect(described_class.seconds).to be_within(2).of(Time.now.to_i - 1_764_930_000)
      end

      # A tool that answered with an error message has not answered with a number.
      it 'reads nothing out of error text' do
        present(:unix => false, :windows_boot_time => 'Get-CimInstance : The RPC server is unavailable.')

        expect(described_class.seconds).to be_nil
      end

      # A clock that reads a boot time in the future gives a negative uptime, which is not an answer.
      it 'answers nil rather than a negative number when the boot time is ahead of the clock' do
        present(:sysctl_boottime => "{ sec = #{Time.now.to_i + 600}, usec = 0 } Fri Dec  5 10:20:00 2025\n")

        expect(described_class.seconds).to be_nil
      end

      # /proc/uptime is a file any reader can be handed garbage through, and a parse that turns it into zero says the
      # host booted a moment ago.
      it 'answers nil for a /proc/uptime it cannot read as a number' do
        present(:proc_uptime => "not a number\n")

        expect(described_class.seconds).to be_nil
      end

      it 'answers nil when no path on this host can answer' do
        present

        expect(described_class.seconds).to be_nil
      end
    end
  end
end
