# frozen_string_literal: true

require 'system'

class System
  # The load the current host is under, averaged over the last one, five and fifteen minutes.
  #
  # A load average is the number of processes wanting a processor, so it is a Float that moves continuously rather
  # than a count. Windows keeps no such figure and so answers nil for each of the three, which is a caller's cue to
  # show nothing rather than a zero it would chart as an idle host.
  #
  # @since 1.0.0
  module LoadAverage
    class << self
      # The object that answers each platform fact these methods consult. Replace it to present another host.
      #
      # @return [LoadAverage::Adapter]
      # @since 1.0.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the facts these methods consult.
      #
      # @since 1.0.0
      attr_writer :adapter

      # The load average over the last minute.
      #
      # @return [Float, nil] nil on a host that keeps no load average.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def one_minute
        average(0)
      end

      # The load average over the last five minutes.
      #
      # @return [Float, nil] nil on a host that keeps no load average.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def five_minutes
        average(1)
      end

      # The load average over the last fifteen minutes.
      #
      # @return [Float, nil] nil on a host that keeps no load average.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def fifteen_minutes
        average(2)
      end

      private

      def average(index)
        averages = from_unix

        averages && averages[index]
      end

      # Windows keeps no load average, so nothing is asked there and nothing is run to look for one.
      def from_unix
        return unless adapter.unix?

        from_proc || from_sysctl
      end

      # `/proc/loadavg` prints the three averages and then the running and last process ids.
      def from_proc
        answer = adapter.proc_loadavg

        floats(answer.split.first(3)) if answer
      end

      # `sysctl -n vm.loadavg` prints them inside braces, so the first token is punctuation rather than a number.
      def from_sysctl
        answer = adapter.sysctl_loadavg

        floats(answer.scan(/\d+(?:[.,]\d+)?/)) if answer
      end

      # The three averages, or nothing: a locale the child did not control can write the decimal point as a comma,
      # and a token that is not a number at all means the reading is not one either. Answering three floats from two
      # numbers would put a wrong figure in front of a caller.
      def floats(tokens)
        values = tokens.map { |token| Float(token.to_s.tr(',', '.'), :exception => false) }

        values if values.length == 3 && values.none? { |value| value.nil? || value.negative? }
      end
    end

    # The platform facts the three averages consult, one method per source. The default reads the real host; a spec
    # replaces it with one whose answers it chooses, so every path is exercised on every runner.
    #
    # A source answers nil rather than raising when this host cannot provide it.
    #
    # @since 1.0.0
    class Adapter
      # Where a Linux host states its load averages.
      LOADAVG = '/proc/loadavg'

      # The contents of `/proc/loadavg`, on a host that has one.
      #
      # @return [String, nil]
      def proc_loadavg
        File.read(LOADAVG) if File.exist?(LOADAVG)
      rescue SystemCallError
        nil
      end

      # What `sysctl -n vm.loadavg` prints on a UNIX host, read without a shell.
      #
      # @return [String, nil]
      def sysctl_loadavg
        Helpers::Child.run('sysctl', '-n', 'vm.loadavg')
      end

      # Whether this host has `sysctl`, which Windows does not.
      def unix?
        System::OS.unix?
      end
    end
  end
end
