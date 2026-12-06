# frozen_string_literal: true

require 'system'

class System
  # How long the current host has been up.
  #
  # The answer is whole seconds, because that is what every source can state without disagreement, and nil when no
  # path on the host can state one rather than a zero a caller would format as "just booted".
  #
  # @since 1.0.0
  module Uptime
    # A FILETIME counts 100-nanosecond intervals, and starts in 1601 rather than at the epoch every clock here counts
    # from.
    FILETIME_INTERVALS = 10_000_000

    # The seconds between 1601 and the epoch.
    FILETIME_EPOCH = 11_644_473_600

    class << self
      # The object that answers each platform fact {seconds} consults. Replace it to present another host.
      #
      # @return [Uptime::Adapter]
      # @since 1.0.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the facts {seconds} consults, and forget the boot moment read from the one before it.
      #
      # @since 1.0.0
      def adapter=(new_adapter)
        @booted = nil
        @adapter = new_adapter
      end

      # The time since this host booted.
      #
      # @return [Integer, nil] Seconds, or nil when no path on this host can answer.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def seconds
        from_proc || from_sysctl || from_windows
      end

      private

      # `/proc/uptime` prints the uptime and then the seconds spent idle, and only the first field is the uptime. A
      # file that does not begin with a number says nothing about the uptime, and reading it as zero would say the host
      # booted a moment ago.
      def from_proc
        second = adapter.proc_uptime.to_s[/\A\s*(\d+)/, 1]

        elapsed(second.to_i) if second
      end

      # A host states when it booted rather than how long it has been up, and the distance from then to now is the
      # uptime. macOS writes `{ sec = ..., usec = ... }` and then the same moment written out; OpenBSD and NetBSD print
      # the seconds alone. Both are seconds since the epoch, so both are read the same way once the shape is found.
      def from_sysctl
        return unless adapter.unix?

        booted = adapter.sysctl_boottime
        second = booted && (booted[/sec = (\d+)/, 1] || booted[/\A\s*(\d{9,})\s*\z/, 1])

        elapsed(Time.now.to_i - second.to_i) if second
      end

      # The Windows operating system class states when the host booted, and this clock does the subtracting. That moment
      # is read once, because it cannot move, where asking the tool for the difference meant starting a process on every
      # call to answer a number the caller could have worked out.
      def from_windows
        return if adapter.unix?

        epoch = (@booted ||= boot_epoch)
        elapsed(Time.now.to_i - epoch) if epoch
      end

      # The last boot as an epoch second, from the FILETIME the Windows operating system class reports: 100-nanosecond
      # intervals counted from 1601.
      def boot_epoch
        ticks = Integer(adapter.windows_boot_time.to_s.strip, :exception => false)
        return unless ticks

        (ticks / FILETIME_INTERVALS) - FILETIME_EPOCH
      end

      # A boot time ahead of the clock reads as a negative age, which is not an answer at all.
      def elapsed(seconds)
        seconds if seconds && !seconds.negative?
      end
    end

    # The platform facts {Uptime.seconds} consults, one method per source. The default reads the real host; a spec
    # replaces it with one whose answers it chooses, so every path is exercised on every runner.
    #
    # A source answers nil rather than raising when this host cannot provide it, and {Uptime.seconds} then moves on.
    #
    # @since 1.0.0
    class Adapter
      # Where a Linux host states its uptime, in seconds.
      UPTIME = '/proc/uptime'

      # The contents of `/proc/uptime`, on a host that has one.
      #
      # @return [String, nil]
      def proc_uptime
        File.read(UPTIME) if File.exist?(UPTIME)
      rescue SystemCallError
        nil
      end

      # What `sysctl -n kern.boottime` prints on a UNIX host, read without a shell.
      #
      # @return [String, nil]
      def sysctl_boottime
        Helpers::Child.run('sysctl', '-n', 'kern.boottime')
      end

      # The last boot, as the FILETIME the Windows operating system class reports, so that the subtraction happens here
      # rather than inside a process the call has to start.
      #
      # @return [String, nil]
      def windows_boot_time
        query = '$os = Get-CimInstance Win32_OperatingSystem; [long]$os.LastBootUpTime.ToFileTimeUtc()'

        Helpers::Child.run(*Helpers::Powershell.query(query))
      end

      # Whether this host has `sysctl`, which Windows does not.
      def unix?
        System::OS.unix?
      end
    end
  end
end
