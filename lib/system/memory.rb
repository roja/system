# frozen_string_literal: true

require 'system'

class System
  # Information about the memory the current host has installed and can still hand out.
  #
  # The total is fixed at boot and the answer is in bytes, so a caller can divide by it. What is available moves with
  # every allocation, so it is read afresh each time, and it is an estimate by nature: a host that cannot state one
  # answers nil rather than a made-up figure.
  #
  # @since 1.0.0
  module Memory
    # Raised when no path on this host can answer with a total, rather than answering zero.
    #
    # @since 1.0.0
    class UnknownTotal < StandardError; end

    # The paths the total consults, in the order it consults them, named as a caller would recognise them.
    #
    # @since 1.0.0
    SOURCES = '/proc/meminfo, sysctl -n hw.memsize and Win32_OperatingSystem'

    class << self
      # The object that answers each platform fact these methods consult. Replace it to present another host, which is
      # how every path is exercised on every runner.
      #
      # @return [Memory::Adapter]
      # @since 1.0.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the facts these methods consult.
      #
      # @since 1.0.0
      attr_writer :adapter

      # The memory installed in this host.
      #
      # @return [Integer] Bytes.
      # @raise [UnknownTotal] when no path on this host can answer.
      # @since 1.0.0
      def total_bytes
        total = from_proc || from_sysctl || from_windows
        return total if total

        raise UnknownTotal, "the total memory is unknown on this host: #{SOURCES} all answered nothing"
      end

      # The memory a process can still be given without the host swapping, which is what `MemAvailable` states.
      #
      # @return [Integer, nil] Bytes, or nil on a host that cannot state one.
      # @since 1.0.0
      def available_bytes
        from_proc_available || from_windows_available
      end

      private

      def from_proc
        meminfo_field(/^MemTotal:\s+(\d+)/)
      end

      # MemAvailable arrived in Linux 3.14. MemFree, the older figure, counts only what is untouched and would
      # understate what a process can be given, so a kernel without MemAvailable answers nil here.
      def from_proc_available
        meminfo_field(/^MemAvailable:\s+(\d+)/)
      end

      def from_sysctl
        return unless adapter.unix?

        bytes(adapter.sysctl_memsize)
      end

      def from_windows(index = 0)
        return if adapter.unix?

        kilobytes(adapter.windows_memory.to_s.split[index])
      end

      def from_windows_available
        from_windows(1)
      end

      def meminfo_field(pattern)
        info = adapter.proc_meminfo
        match = info && info[pattern, 1]

        kilobytes(match)
      end

      # The Linux file and the Windows class both state kilobytes, so every path out of this class multiplies once.
      def kilobytes(value)
        number = value.to_i

        number * 1024 if number.positive?
      end

      # `hw.memsize` states bytes already, and nothing multiplies them again.
      def bytes(value)
        value && Integer(value.strip, :exception => false)
      end
    end

    # The platform facts {Memory.total_bytes} and {Memory.available_bytes} consult, one method per source. The default
    # reads the real host; a spec replaces it with one whose answers it chooses, so every path is exercised on every
    # runner.
    #
    # A source answers nil rather than raising when this host cannot provide it, and the callers then move on.
    #
    # @since 1.0.0
    class Adapter
      # Where a Linux host states its memory, in kilobytes.
      MEMINFO = '/proc/meminfo'

      # The installed memory in bytes, as `sysctl -n hw.memsize` prints it on macOS.
      #
      # @return [String, nil]
      def sysctl_memsize
        IO.popen(['sysctl', '-n', 'hw.memsize'], :err => File::NULL, &:read)
      rescue SystemCallError
        nil
      end

      # The total and the free memory the Windows operating system class reports, in kilobytes on one line.
      #
      # @return [String, nil]
      def windows_memory
        query = '$os = Get-CimInstance Win32_OperatingSystem; ' \
                '"$($os.TotalVisibleMemorySize) $($os.FreePhysicalMemory)"'

        IO.popen(['powershell', '-NoProfile', '-NonInteractive', '-Command', query], :err => File::NULL, &:read)
      rescue SystemCallError
        nil
      end

      # The contents of `/proc/meminfo`, on a host that has one.
      #
      # @return [String, nil]
      def proc_meminfo
        File.read(MEMINFO) if File.exist?(MEMINFO)
      rescue SystemCallError
        nil
      end

      # Whether this host has `sysctl`, which Windows does not.
      def unix?
        System::OS.unix?
      end
    end
  end
end
