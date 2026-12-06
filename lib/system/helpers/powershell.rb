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
      end
    end
  end
end
