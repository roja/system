# frozen_string_literal: true

class System
  module Helpers
    # Where the Windows interpreter that answers every Windows figure lives, and the arguments that run one query in it.
    #
    # The name `powershell` is resolved through `PATH` and `PATHEXT`, so a `powershell.bat` anywhere earlier on the path
    # answers in its place, and the figures a caller gets are then whatever that file prints. Windows installs the
    # interpreter under its own directory, which no search can redirect, so it is named in full.
    #
    # @since 1.0.0
    module Powershell
      # The variables Windows sets to name its own directory, in the order they are read.
      #
      # @since 1.0.0
      DIRECTORIES = %w[SystemRoot windir].freeze

      # Where the interpreter sits below that directory.
      #
      # @since 1.0.0
      PATH = %w[System32 WindowsPowerShell v1.0 powershell.exe].freeze

      # How long a query is given before the interpreter is killed, in seconds. Starting this interpreter costs more
      # than every other child this library runs: 1.3 s typical and 4.1 to 4.9 s cold on a Windows runner, and past 10 s
      # on a runner whose other work is beside it, where the default deadline killed two right answers in one cell. A
      # query killed while the platform is answering turns a right answer into a raised error, so this is six times the
      # cold start rather than the milliseconds a `nproc` needs.
      #
      # @since 1.0.0
      DEADLINE = 30

      class << self
        # The interpreter's own path where the host names its Windows directory, and the name on the path where it does
        # not.
        #
        # @return [String]
        # @since 1.0.0
        def path
          directory = DIRECTORIES.filter_map { |name| ENV.fetch(name, nil) }.reject(&:empty?).first
          return 'powershell' if directory.nil?

          File.join(directory, *PATH)
        end

        # The arguments that run one query: no profile to read, no prompt to answer, and the statement itself.
        #
        # @param [String] statement
        # @return [Array<String>]
        # @since 1.0.0
        def query(statement)
          [path, '-NoProfile', '-NonInteractive', '-Command', statement]
        end

        # Run one query in the interpreter and answer what it printed. Every Windows figure goes through here, so the
        # deadline is decided in one place rather than taken from a default that suits a tool answering in
        # milliseconds.
        #
        # @param [String] statement
        # @return [String, nil]
        # @raise [Helpers::Child::TimedOut] when the interpreter outlives {DEADLINE}.
        # @since 1.0.0
        def run(statement)
          Helpers::Child.run(*query(statement), :deadline => DEADLINE)
        end
      end
    end
  end
end
