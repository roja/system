# frozen_string_literal: true

class System
  module Helpers
    # The figures the tools these modules read print, parsed in the one call shape every supported interpreter takes.
    #
    # `Integer(token, :exception => false)` and `Float(token, :exception => false)` answer the figure or nil on a full
    # interpreter, and the second argument is what asks for nil rather than an exception. An embedded build's
    # `Integer()` and `Float()` take one argument, so that hash arrives as a base or as an extra argument and the call
    # raises where its reader promised nil. The calls here take one argument on every interpreter and answer the same
    # figure or nil, which is what those readers document.
    #
    # Parsing a token that is not a number answers nil rather than a figure: `to_i` and `to_f` answer zero, which a
    # caller cannot tell from a host that states zero.
    #
    # @since 2.0.0
    module Numbers
      # One token read as a whole number, or nil where it is not one.
      #
      # @param [#to_s, nil] token
      # @return [Integer, nil]
      # @since 2.0.0
      def integer(token)
        Integer(token.to_s.strip)
      rescue ArgumentError, TypeError
        nil
      end
      module_function :integer

      # One token read as a figure with a decimal point, or nil where it is not one.
      #
      # @param [#to_s, nil] token
      # @return [Float, nil]
      # @since 2.0.0
      def float(token)
        Float(token.to_s.strip)
      rescue ArgumentError, TypeError
        nil
      end
      module_function :float
    end
  end
end
