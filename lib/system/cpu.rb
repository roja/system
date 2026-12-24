# frozen_string_literal: true

require 'system'
require 'system/cpu/adapter'
require 'system/cpu/blocks'
require 'system/cpu/core'
require 'system/cpu/counters'
require 'system/cpu/physical'
require 'system/cpu/quota'
require 'system/cpu/topology_facts'

class System
  # Information about the current CPU(s) running on the current system.
  #
  # @since 0.1.1
  class CPU
    # Raised when no path on this host can answer with a count, rather than guessing one.
    #
    # @since 1.0.0
    class UnknownCount < StandardError; end

    # Raised when the Windows counter set names a number of processors this host's count does not, rather than placing
    # a reading on a core it does not belong to or dropping a processor the set names.
    #
    # @since 2.0.0
    class MismatchedCores < StandardError; end

    # The paths the count consults, in the order it consults them, named as a caller would recognise them.
    #
    # @since 1.0.0
    SOURCES = '/proc/cpuinfo, /sys/devices/system/cpu/present, sysctl -n hw.ncpu, NUMBER_OF_PROCESSORS and ' \
              'Runtime.availableProcessors'

    class << self
      include Blocks
      include Physical

      # The object that answers each platform fact {count} consults. Replace it to present another host, which is how
      # every path is exercised on every runner.
      #
      # @return [CPU::Adapter]
      # @since 1.0.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the facts {count} consults. Another host means another answer, so the memo of the last one goes.
      #
      # @since 1.0.0
      def adapter=(new_adapter)
        @adapter = new_adapter
        @count = nil
        @cores = nil
        @physical = nil
        @physical_known = false
        @cpuinfo_known = false
        @cpuinfo = nil
      end

      # The machine's architecture, as one name a caller can compare against rather than the spelling its platform
      # happens to use. `x86_64`, `amd64`, `x64` and Windows' code 9 all answer `:x86_64`; `aarch64`, `arm64` and
      # Windows' code 12 all answer `:arm64`; the 32-bit x86 and ARM families answer `:x86` and `:arm`. A machine with
      # no shorter name answers its own, lower case, and a host that states nothing answers nil.
      #
      # This is the machine rather than the interpreter: an x86_64 Ruby running under Rosetta on an Apple silicon Mac
      # answers `:arm64`, because that is the hardware the binaries a build picks will run on. `RbConfig`, which names
      # what this Ruby was built for, is not read for it. The adapter keeps the answer, because the machine does not
      # change while a process runs, and reading it builds no core list and reads no `/proc/cpuinfo`.
      #
      # @return [Symbol, nil]
      # @since 2.1.0
      def architecture
        adapter.architecture
      end

      # Whether this process runs under the platform's translation of another architecture, which is slower and picks
      # an emulated binary where a native one exists.
      #
      # macOS answers through `sysctl.proc_translated`: true for an x86_64 Ruby under Rosetta 2 on an Apple silicon
      # Mac and false on a native one, including an Intel Mac, which has no such key. A child started by a translated
      # process is translated too, because macOS hands it its parent's architecture, so this answers for the process.
      # Windows answers true where {architecture} is `:arm64` and this Ruby was built for x86 or x64, which is what an
      # emulated interpreter on Windows on Arm is. Linux and the BSDs answer nil rather than false: user-mode
      # emulation there reports the emulated machine to `uname`, and the platform states nothing this library can
      # read. The answer is kept, because a process is translated or it is not, and does not change while it runs.
      #
      # @return [true, false, nil] nil where the platform states nothing this library can read.
      # @since 2.1.0
      def translated?
        adapter.translated?
      end

      # The number of CPUs installed on this host, including individual cores.
      #
      # This is what the machine has rather than what this process may use: a process pinned to a subset of the CPUs
      # with `taskset`, `docker run --cpuset-cpus` or a JVM limit sees fewer, and {usable} answers that figure. The
      # installed count changes only on CPU hotplug, so the first answer is kept for the life of the process. When no
      # path answers, this raises rather than guessing, because callers put the count straight into a pool size or a
      # ratio.
      #
      # @return [Integer] Count of CPU cores.
      # @raise [UnknownCount] when no path on this host can answer.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 0.1.1
      def count
        @count ||= probe
      end

      # The number of physical cores installed on this host, counted once each across the sockets and hardware
      # threads a processor presents, where {count} answers every logical CPU. This is the figure a caller sizes a
      # thread pool or a benchmark run from when it wants work per core rather than per hardware thread.
      #
      # Linux counts the distinct `(physical id, core id)` pairs in the one `/proc/cpuinfo` read {count} and {cores}
      # already take, and falls back to each CPU's sysfs topology where the kernel writes neither field (arm64 kernels
      # write neither); macOS answers `hw.physicalcpu`, FreeBSD `kern.smp.cores` and Windows the sum of each socket's
      # `NumberOfCores`. The number of cores does not change while a process runs, so the first answer is kept, and
      # replacing {adapter} clears it.
      #
      # This answers nil rather than raising where the platform states no core count: {count} raises because callers
      # divide by it, while this is a second figure beside it.
      #
      # @return [Integer, nil] nil on a host that states no physical core count.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 2.1.0
      def physical
        return @physical if @physical_known

        @physical_known = true
        @physical = probe_physical
      end

      # The number of CPUs this process may use, which is fewer than {count} where the process is pinned to a subset.
      # It is read on every call rather than kept, because a running process can be moved between CPUs.
      #
      # This is the set of CPUs the process may run on, so a cgroup CPU quota, which limits time rather than a set,
      # does not change it: `--cpus=1` beside `--cpuset-cpus=0-1` still answers 2.
      #
      # @return [Integer]
      # @raise [UnknownCount] when neither this process's own limit nor {count} can answer.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def usable
        positive(adapter.nprocessors) || count
      end

      # The cores this host states, one entry per core.
      #
      # Linux lists every core in `/proc/cpuinfo`, so each entry answers the kernel's index, the physical core it
      # belongs to and its live speed. Windows states no list and no topology, but names each processor in its
      # `Processor Information` counter set, so an entry there answers its position in that order and the reading that
      # processor states. macOS states counts and per-socket facts and no per-core figure, so an entry there answers
      # its position and nothing else.
      #
      # The list is built once, from the readings it needs and no more: the text of `/proc/cpuinfo` that {count} has
      # already read on Linux, where that file is generated per read rather than served from the page cache, and one
      # pass of the counter set on Windows. Nothing in `require`, {count} or {usable} builds it, so a caller who wants
      # one number does not pay for a list.
      #
      # @return [Array<CPU::Core>]
      # @raise [UnknownCount] when no path on this host can answer a count.
      # @raise [MismatchedCores] when the counter set names a number of processors {count} does not.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 2.0.0
      def cores
        @cores ||= build_cores
      end

      private

      def probe
        count = from_proc || from_present || from_sysctl || from_environment || from_java
        return count if count

        raise UnknownCount, "the CPU count is unknown on this host: #{SOURCES} all answered nothing"
      end

      def from_java
        positive(adapter.java_processors)
      end

      # Each processor in /proc/cpuinfo opens a block of facts with a `processor` line. Some kernels, arm64 among
      # them, list the CPUs without one, and then the file cannot answer.
      def from_proc
        text = cpuinfo
        text && positive(text.scan(/^processor\s*:/).size)
      end

      # The one read of `/proc/cpuinfo`, kept for the life of the process. The file is generated per read rather than
      # served from the page cache, so a second read is a cost paid twice for one answer, and the count and the list
      # both take it from here.
      def cpuinfo
        return @cpuinfo if @cpuinfo_known

        @cpuinfo_known = true
        @cpuinfo = adapter.proc_cpuinfo
      end

      # One core per block the kernel lists. A host that states no list answers one entry per CPU it counts, which is
      # a position rather than a guess at a topology it does not have, and the speed of each where the platform states
      # one per processor through a counter set.
      def build_cores
        blocks = core_blocks
        return blocks.each_with_index.map { |block, position| core_from(block, position) } unless blocks.empty?

        speeds = Counters.new(adapter, count).speeds
        Array.new(count) { |position| Core.new(:index => position, :mhz => speeds[position]) }
      end

      # `/proc/cpuinfo` separates one processor's facts from the next with a blank line.
      def core_blocks
        text = cpuinfo
        return [] unless text

        blocks = text.split(/\n\s*\n/).map(&:strip).reject(&:empty?)
        blocks.length == count ? blocks : []
      rescue UnknownCount
        []
      end

      # The kernel also lists which CPUs it has, as one set of numbers and ranges, and a kernel whose `/proc/cpuinfo`
      # names no processor still writes it.
      def from_present
        list = adapter.present_cpus
        positive(count_in(list)) if list
      end

      # What the set adds up to: `0-3,8-11` is the four CPUs from 0 to 3, then the four from 8 to 11.
      def count_in(list)
        list.scan(/\d+(?:-\d+)?/).sum { |span| length_of(span) }
      end

      # A single number is one CPU, and a range is every number from its first to its last.
      def length_of(span)
        first, last = span.split('-').map(&:to_i)

        (last && last >= first ? last : first) - first + 1
      end

      # `sysctl -n hw.ncpu` prints the count and nothing else. Windows has no sysctl, so it is not asked there.
      def from_sysctl
        return unless adapter.unix?

        answer = adapter.sysctl
        answer && positive(answer[/\d+/].to_i)
      end

      def from_environment
        answer = adapter.number_of_processors
        answer && positive(Helpers::Numbers.integer(answer))
      end

      def positive(value)
        value if value.is_a?(Integer) && value.positive?
      end
    end
  end
end
