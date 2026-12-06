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
    class << self
      # The object that answers each platform fact {seconds} consults. Replace it to present another host.
      #
      # @return [Uptime::Adapter]
      # @since 1.0.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the facts {seconds} consults.
      #
      # @since 1.0.0
      attr_writer :adapter

      # The time since this host booted.
      #
      # @return [Integer, nil] Seconds, or nil when no path on this host can answer.
      # @since 1.0.0
      def seconds
        from_proc || from_sysctl || from_windows
      end

      private

      # `/proc/uptime` prints the uptime and then the seconds spent idle, and only the first field is the uptime.
      def from_proc
        answer = adapter.proc_uptime

        elapsed(answer.to_f.to_i) if answer && !answer.strip.empty?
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

      # The Windows operating system class knows the last boot time, and the platform subtracts it from its own clock.
      def from_windows
        return if adapter.unix?

        answer = adapter.windows_uptime

        elapsed(Integer(answer.strip, :exception => false)) if answer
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

      # The seconds since the last boot, which the Windows operating system class subtracts from its own clock.
      #
      # @return [String, nil]
      def windows_uptime
        query = '$os = Get-CimInstance Win32_OperatingSystem; ' \
                '[int]((Get-Date) - $os.LastBootUpTime).TotalSeconds'

        Helpers::Child.run('powershell', '-NoProfile', '-NonInteractive', '-Command', query)
      end

      # Whether this host has `sysctl`, which Windows does not.
      def unix?
        System::OS.unix?
      end
    end
  end
end
