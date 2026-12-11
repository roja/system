# frozen_string_literal: true

require 'system'

class System
  class CPU
    # One pass of the `Processor Information` counter set, as `typeperf` prints it under the C locale: a header naming
    # one counter per processor, then the reading of each under it.
    #
    # Windows names each processor as a `(NUMA node, index)` pair, which is the only per-core name it states, so the
    # pair is the whole mapping: sorting it gives the order the host itself numbers its processors in. A field whose
    # instance is no pair, such as the set's `_Total`, names no processor. A pass naming a number of processors the
    # count does not is refused rather than trimmed, because a reading placed by either figure alone would sit on a
    # core it does not belong to.
    #
    # @since 2.0.0
    class Counters
      # @param adapter [CPU::Adapter] where this host's counter set is read.
      # @param count [Integer] the processors this host counts.
      def initialize(adapter, count)
        @adapter = adapter
        @count = count
      end

      # The reading each processor states, in the order the host numbers its processors, or nothing where this host
      # states no reading: a UNIX host keeps no such set, and a set that will not open prints no counter to read.
      #
      # @return [Array<Float>]
      # @raise [CPU::MismatchedCores] when the set names a number of processors the count does not.
      def speeds
        return [] if @adapter.unix?

        readings = readings_in(@adapter.processor_frequency.to_s)
        refuse_uneven(readings.length)

        readings
      end

      private

      # Each processor's reading, from the counters named in the header and the numbers under them. A pass that names
      # no counter, or states no row, has no reading to give.
      def readings_in(text)
        lines = text.lines.map { |line| line.scan(/"([^"]*)"/).flatten }
        header, readings = row_under(lines)
        return [] unless header

        pairs_in(header).sort.map { |_, column| Float(readings[column].to_s, :exception => false) }
      end

      # The counter header, and the row of readings under it, where the pass printed a row as wide as its header.
      def row_under(lines)
        header = lines.index { |fields| fields.any? { |field| field.include?('Processor Information(') } }
        readings = header && lines[header + 1]

        [lines[header], readings] if readings && readings.length == lines[header].length
      end

      # A pass naming a number of processors the count does not is refused rather than trimmed, because a reading placed
      # by either figure alone would sit on a core it does not belong to. A pass that names no processor states nothing
      # at all, which is what a host whose set will not open gives, and nothing about it disagrees.
      def refuse_uneven(named)
        return if named.zero? || named == @count

        raise MismatchedCores, "the Processor Information counter set names #{named} processors and this host " \
                               "counts #{@count}"
      end

      # The pair each counter field names, beside the field it sits in. Every field is quoted because the pair's comma
      # sits inside one, so the quotes are what separate them rather than the commas they hold.
      def pairs_in(fields)
        fields.each_with_index.filter_map do |field, column|
          pair = field.scan(/\((\d+),(\d+)\)/).first

          [pair.map(&:to_i), column] if pair
        end
      end
    end
  end
end
