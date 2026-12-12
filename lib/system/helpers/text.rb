# frozen_string_literal: true

class System
  module Helpers
    # The tag a string carries beside its bytes, and what a reader asks for where the interpreter keeps none.
    #
    # A full interpreter keeps an encoding on every string, and a path or a tool's answer is read as bytes because that
    # is what the host wrote. An embedded build keeps no encodings at all: there is no `Encoding` constant, no
    # `force_encoding`, and a string there is already the bytes it holds. Reading through these two methods states the
    # same intent on both without the caller asking which interpreter it is running under.
    #
    # @since 2.0.0
    module Text
      # One string as the bytes it holds.
      #
      # @param [String] text
      # @return [String]
      # @since 2.0.0
      def binary(text)
        defined?(Encoding) ? text.dup.force_encoding(Encoding::BINARY) : text.dup
      end
      module_function :binary

      # One string read as UTF-8, which is the one encoding every supported host can write a name in.
      #
      # @param [String] text
      # @return [String]
      # @since 2.0.0
      def utf8(text)
        defined?(Encoding) ? text.dup.force_encoding(Encoding::UTF_8) : text.dup
      end
      module_function :utf8
    end
  end
end
