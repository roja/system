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
    SOURCES = '/proc/cpuinfo, sysctl -n hw.ncpu, NUMBER_OF_PROCESSORS and Runtime.availableProcessors'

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
        count = from_proc || from_sysctl || from_environment || from_java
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
