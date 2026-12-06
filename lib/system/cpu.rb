require 'system'
require 'system/cpu/adapter'

class System

  # Information about the current CPU(s) running on the current system.
  #
  # @since 0.1.1
  class CPU

    # Raised when no path on this host can answer with a count, rather than guessing one.
    #
    # @since 0.2.0
    class UnknownCount < StandardError; end

    # The paths the count consults, in the order it consults them, named as a caller would recognise them.
    #
    # @since 0.2.0
    SOURCES = 'Etc.nprocessors, Runtime.availableProcessors, /proc/cpuinfo, sysctl -n hw.ncpu and NUMBER_OF_PROCESSORS'.freeze

    class << self

      # The object that answers each platform fact {count} consults. Replace it to present another host, which is how
      # every path is exercised on every runner.
      #
      # @return [CPU::Adapter]
      # @since 0.2.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the facts {count} consults. Another host means another answer, so the memo of the last one goes.
      #
      # @since 0.2.0
      def adapter=(new_adapter)
        @adapter = new_adapter
        @count = nil
      end

      # The CPU count of the system, including individual CPU cores.
      #
      # A core cannot appear or disappear under a running process, so the first answer is kept for the life of the
      # process. When no path answers, this raises rather than guessing, because callers put the count straight into
      # a pool size or a ratio.
      #
      # @return [Integer] Count of CPU cores.
      # @raise [UnknownCount] when no path on this host can answer.
      # @since 0.1.1
      def count
        @count ||= probe
      end

      private

      def probe
        count = from_etc || from_java || from_proc || from_sysctl || from_environment
        return count if count

        raise UnknownCount, "the CPU count is unknown on this host: #{SOURCES} all answered nothing"
      end

      def from_etc
        positive(adapter.nprocessors)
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
