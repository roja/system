# frozen_string_literal: true

require 'system'
require 'system/cpu/adapter'

class System
  # Information about the current CPU(s) running on the current system.
  #
  # @since 0.1.1
  class CPU
    # Raised when no path on this host can answer with a count, rather than guessing one.
    #
    # @since 1.0.0
    class UnknownCount < StandardError; end

    # The paths the count consults, in the order it consults them, named as a caller would recognise them.
    #
    # @since 1.0.0
    SOURCES = '/proc/cpuinfo, /sys/devices/system/cpu/present, sysctl -n hw.ncpu, NUMBER_OF_PROCESSORS and ' \
              'Runtime.availableProcessors'

    class << self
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
        cpuinfo = adapter.proc_cpuinfo
        cpuinfo && positive(cpuinfo.scan(/^processor\s*:/).size)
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
        answer && positive(Integer(answer, :exception => false))
      end

      def positive(value)
        value if value.is_a?(Integer) && value.positive?
      end
    end
  end
end
