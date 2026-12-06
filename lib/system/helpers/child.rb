# frozen_string_literal: true

class System
  module Helpers
    # Runs a program without a shell, under the environment the tool's output needs.
    #
    # A child inherits the caller's locale, and several of the tools these modules read localise what they print:
    # macOS `sysctl -n vm.loadavg` writes `{ 2,97 2,36 2,10 }` where the locale has a comma for the decimal point,
    # which a decimal-point parser reads as the three numbers 2, 97 and 2. The tools that state numbers therefore run
    # under `LC_ALL=C`. A tool whose output names a path does not: there the caller's own locale is what decides
    # whether a path can be written at all.
    #
    # @since 1.0.0
    module Child
      # The environment a child runs with, so every tool prints the numbers a parser expects.
      #
      # @since 1.0.0
      NUMBERS = { 'LC_ALL' => 'C' }.freeze

      class << self
        # Run a program whose output states numbers, and answer what it printed.
        #
        # @param command [Array<String>] The program and its arguments, run without a shell.
        # @return [String, nil] nil when the program cannot be started.
        # @since 1.0.0
        def run(*command)
          IO.popen(NUMBERS, command, :err => File::NULL, &:read)
        rescue SystemCallError
          nil
        end

        # Run a program whose output names paths, and answer the bytes it printed.
        #
        # The bytes are tagged binary rather than with the process's encoding, because a path is whatever bytes the
        # host keeps for it: under `LANG=C` a non-ASCII path arrives as US-ASCII-tagged bytes, and matching that
        # raises `ArgumentError` on the first mount point a user named in their own alphabet.
        #
        # @param command [Array<String>] The program and its arguments, run without a shell.
        # @return [String, nil] nil when the program cannot be started.
        # @since 1.0.0
        def run_bytes(*command)
          IO.popen(command, :err => File::NULL, &:read)&.force_encoding(Encoding::BINARY)
        rescue SystemCallError
          nil
        end
      end
    end
  end
end
