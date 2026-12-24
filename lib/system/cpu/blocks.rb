# frozen_string_literal: true

require 'system'

class System
  # The physical core count the CPU counts beside {CPU.count}.
  class CPU
    # The fields one `/proc/cpuinfo` block states, read out of that text so that the count, the core list and the
    # physical core count all read a block the same way.
    #
    # @api private
    # @since 2.1.0
    module Blocks
      private

      def core_from(block, position)
        Core.new(
          :index => integer_in(block, 'processor') || position,
          :core_id => integer_in(block, 'core id'),
          :physical_id => integer_in(block, 'physical id'),
          :mhz => float_in(block, 'cpu MHz')
        )
      end

      # A fact a block states as one whole number, or nil where it states none.
      def integer_in(block, name)
        value = block[/^#{Regexp.escape(name)}\s*:\s*(\d+)/, 1]
        value&.to_i
      end

      # A fact a block states as a decimal, which is how the kernel states a live speed.
      def float_in(block, name)
        value = block[/^#{Regexp.escape(name)}\s*:\s*([\d.]+)/, 1]
        value&.to_f
      end
    end
  end
end
