# frozen_string_literal: true

require 'system'

class System
  # Information about the memory this host can give a process, and can still hand out.
  #
  # The total is fixed at boot and the answer is in bytes, so a caller can divide by it. What is available moves with
  # every allocation, so it is read afresh each time, and it is an estimate by nature: a host that cannot state one
  # answers nil rather than a made-up figure. In a container, both figures are the smaller of the host's and the
  # container's own limit, because the limit is what the process is held to.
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
    SOURCES = '/proc/meminfo, sysctl -n hw.memsize, hw.physmem or hw.physmem64, and Win32_OperatingSystem'

    # The counters `vm_stat` prints that name memory a process can still be given on macOS: the pages nothing holds,
    # the two classes the kernel reclaims, and the pages it may discard. Wired, active and compressed pages are left
    # out, since a caller cannot be given them.
    #
    # @since 2.0.0
    PAGES_AVAILABLE = ['Pages free', 'Pages inactive', 'Pages speculative', 'Pages purgeable'].freeze

    class << self
      # The object that answers each platform fact these methods consult. Replace it to present another host, which is
      # how every path is exercised on every runner.
      #
      # @return [Memory::Adapter]
      # @since 1.0.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the facts these methods consult, and forget the total read from the one before it.
      #
      # @since 1.0.0
      def adapter=(new_adapter)
        @installed_memory = nil
        @adapter = new_adapter
      end

      # The memory this host can give a process: the installed total, or a container's own limit where one is set
      # below it, because that limit is what the process is held to.
      #
      # @return [Integer] Bytes.
      # @raise [UnknownTotal] when no path on this host can answer.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def total_bytes
        installed = installed_memory
        limit = container_limit(installed)

        # A container states a limit of its own, and a process there is killed at that limit rather than at the
        # host's total, so the smaller of the two is the memory this process can be given.
        limit || installed
      end

      # The memory a process can still be given without the host swapping: what `MemAvailable` states on Linux, and what
      # the counters `vm_stat` prints state on macOS.
      #
      # @return [Integer, nil] Bytes, or nil on a host that cannot state one.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def available_bytes
        [from_proc_available || from_vm_stat || from_windows_available, cgroup_available].compact.min
      end

      private

      # The installed memory is fixed at boot, and on Windows stating it meant starting a process on every call, so it
      # is read once and the figure kept. What is available moves with every allocation and is never kept.
      def installed_memory
        @installed_memory ||= read_installed_memory
      end

      def read_installed_memory
        from_proc || from_sysctl || from_windows ||
          raise(UnknownTotal, "the total memory is unknown on this host: #{SOURCES} all answered nothing")
      end

      # The limit a container puts on this process, where it is below the host's own total. A cgroup that holds the
      # whole machine imposes nothing, and the host's own figures then stand.
      #
      # The total is the memoised one, because a host states it once at boot and asking again is a process: on macOS
      # every available-memory call read it three times through `sysctl` only to find no limit and answer nil.
      def container_limit(installed = nil)
        limit = adapter.cgroup_limit
        return unless limit

        installed ||= begin
          installed_memory
        rescue UnknownTotal
          nil
        end

        limit if installed && limit < installed
      end

      # What is left under the container's limit, which `/proc/meminfo` does not state: that file carries the host's
      # figures, so a process capped at 256 MiB reads the host's 40 GiB and is killed long before then. The pages the
      # container holds count against it, page cache included, so this is a floor a caller can rely on rather than a
      # forecast of what will be free.
      def cgroup_available
        limit = container_limit
        usage = adapter.cgroup_usage
        return unless limit && usage

        [limit - usage, 0].max
      end

      def from_proc
        meminfo_field(/^MemTotal:\s+(\d+)/)
      end

      # MemAvailable arrived in Linux 3.14. MemFree, the older figure, counts only what is untouched and would
      # understate what a process can be given, so a kernel without MemAvailable answers nil here.
      def from_proc_available
        meminfo_field(/^MemAvailable:\s+(\d+)/)
      end

      # macOS states no `MemAvailable`. `vm_stat` prints the kernel's memory counters as whole pages, under a header
      # that states the size of one, and four of them are memory a process can still be given: free pages are
      # untouched, inactive and speculative pages are reclaimable, and purgeable pages the kernel may discard without
      # writing them anywhere. Wired, active and compressed pages are not, so a sum over every line would answer the
      # installed total. The page size is read from the same output rather than from a second tool, so the count and
      # the unit it is counted in cannot come from two different answers.
      def from_vm_stat
        return unless adapter.unix?

        text = adapter.vm_stat.to_s
        page_size = text[/page size of (\d+) bytes/, 1]
        return unless page_size

        pages = PAGES_AVAILABLE.sum { |label| text[/^#{label}:\s+(\d+)/, 1].to_i }

        pages * Integer(page_size) if pages.positive?
      end

      # macOS states the installed memory in hw.memsize; FreeBSD states it in hw.physmem, and OpenBSD and NetBSD in
      # hw.physmem64. Each is a plain count of bytes, and each host answers exactly one of the three names.
      def from_sysctl
        return unless adapter.unix?

        # A host that does not know one of these names answers an empty string rather than failing, so the first name
        # that *reads* as a figure is the answer, not the first that answers at all.
        [adapter.sysctl_memsize, adapter.sysctl_physmem, adapter.sysctl_physmem64]
          .filter_map { |value| bytes(value) }.first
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
        Helpers::Numbers.integer(value)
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
        Helpers::Child.run('sysctl', '-n', 'hw.memsize')
      end

      # The memory counters macOS prints, as `vm_stat` prints them: one whole-page count per line, under a header
      # stating the size of a page this host counts in.
      #
      # @return [String, nil]
      def vm_stat
        Helpers::Child.run('vm_stat')
      end

      # The installed memory in bytes, as `sysctl -n hw.physmem` prints it on FreeBSD.
      #
      # @return [String, nil]
      def sysctl_physmem
        Helpers::Child.run('sysctl', '-n', 'hw.physmem')
      end

      # The installed memory in bytes, as `sysctl -n hw.physmem64` prints it on OpenBSD and NetBSD.
      #
      # @return [String, nil]
      def sysctl_physmem64
        Helpers::Child.run('sysctl', '-n', 'hw.physmem64')
      end

      # The total and the free memory the Windows operating system class reports, in kilobytes on one line.
      #
      # @return [String, nil]
      def windows_memory
        query = '$os = Get-CimInstance Win32_OperatingSystem; ' \
                '"$($os.TotalVisibleMemorySize) $($os.FreePhysicalMemory)"'

        Helpers::Powershell.run(query)
      end

      # The contents of `/proc/meminfo`, on a host that has one.
      #
      # @return [String, nil]
      def proc_meminfo
        File.read(MEMINFO) if File.exist?(MEMINFO)
      rescue SystemCallError
        nil
      end

      # Where a cgroup states the memory this process is held to: version 2 at the root of the hierarchy, version 1
      # below it. A host with neither is a host without containers, which is what nil means here.
      CGROUP_V2 = '/sys/fs/cgroup'
      CGROUP_V1 = '/sys/fs/cgroup/memory'

      # Where a Linux host states which cgroup this process is in, one line per hierarchy.
      SELF_CGROUP = '/proc/self/cgroup'

      # A limit no host reaches, which is how version 1 says "no limit set" (the number is the largest a signed 64-bit
      # size can hold, rounded down to a page).
      NO_LIMIT = 1 << 60

      # The memory limit the container puts on this process, in bytes.
      #
      # @return [Integer, nil] nil when no limit is set, or when this host keeps no cgroup.
      def cgroup_limit
        limit_in(CGROUP_V2, 'memory.max', self_path(:v2)) ||
          limit_in(CGROUP_V1, 'memory.limit_in_bytes', self_path(:v1))
      end

      # The memory the processes in this container are holding, in bytes.
      #
      # @return [Integer, nil] nil when this host keeps no cgroup.
      def cgroup_usage
        usage_in(CGROUP_V2, 'memory.current', self_path(:v2)) ||
          usage_in(CGROUP_V1, 'memory.usage_in_bytes', self_path(:v1))
      end

      # Whether this host has `sysctl`, which Windows does not.
      def unix?
        System::OS.unix?
      end

      private

      # `/proc/self/cgroup` states the cgroup this process is in, one line per hierarchy: version 2 on the line with
      # no controller, and version 1 on the line naming the memory controller. A host that keeps no such file is a host
      # with no cgroup, and the root of the hierarchy is then the only directory there is to read.
      def self_path(version, text = process_cgroups)
        text.to_s.each_line do |line|
          number, controllers, path = line.strip.split(':', 3)
          next unless path

          return path if version == :v2 ? number == '0' : controllers.to_s.split(',').include?('memory')
        end

        ''
      end

      def process_cgroups
        @process_cgroups ||= File.read(SELF_CGROUP)
      rescue SystemCallError
        ''
      end

      # Every directory a limit can sit in, this process's own cgroup first and the root of the hierarchy last. A
      # systemd unit states its limit below the root, and a container running in the host's cgroup namespace sits below
      # it too, so the root alone is not where the limit that holds this process is written.
      def directories(root, path)
        parts = path.to_s.split('/').reject(&:empty?)

        parts.length.downto(0).map { |depth| File.join(root, *parts.first(depth)) }
      end

      # The smallest limit in the chain, which is the one the process is held to, or nil where every directory in it
      # states that no limit is set.
      def limit_in(root, file, path)
        directories(root, path).filter_map { |directory| stated_limit(cgroup(directory, file)) }.min
      end

      # What the nearest directory in the chain states, which is what this process's own cgroup holds.
      def usage_in(root, file, path)
        directories(root, path).filter_map { |directory| integer(cgroup(directory, file)) }.first
      end

      # A file beside the hierarchy, read as it was written.
      #
      # @return [String, nil]
      def cgroup(directory, file)
        path = File.join(directory, file)
        File.read(path) if File.exist?(path)
      rescue SystemCallError
        nil
      end

      # A limit, which version 2 states as the word "max" and version 1 as a number no host reaches when it is unset.
      def stated_limit(value)
        return if value.nil? || value.strip == 'max'

        limit = integer(value)
        limit if limit && limit < NO_LIMIT
      end

      def integer(value)
        Helpers::Numbers.integer(value)
      end
    end
  end
end
