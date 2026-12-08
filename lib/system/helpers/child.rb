# frozen_string_literal: true

# `IO#wait_readable`, which is how a read is given a deadline without a thread.
require 'io/wait'

class System
  module Helpers
    # Runs a program without a shell, under the environment the tool's output needs, and never for longer than its
    # deadline.
    #
    # A child inherits the caller's locale, and several of the tools these modules read localise what they print:
    # macOS `sysctl -n vm.loadavg` writes `{ 2,97 2,36 2,10 }` where the locale has a comma for the decimal point,
    # which a decimal-point parser reads as the three numbers 2, 97 and 2. The tools that state numbers therefore run
    # under `LC_ALL=C`. A tool whose output names a path runs under `LC_ALL=C.UTF-8` instead: a name is only written
    # where the locale has letters for it, and under `LANG=C` macOS prints `/Volumes/Donne?es` for a volume the user
    # named `Données`, a path that does not exist. UTF-8 is the one locale every supported host can write any name in,
    # and a host without it falls back to the C locale, which is what it did before.
    #
    # A child also inherits none of the caller's patience. A mount on a stale network server makes `df` block for as
    # long as that server is gone, and a wedged management repository makes a Windows query do the same, so every
    # child is given a deadline, killed when it overruns and refused with a {TimedOut} that names it. Answering nil
    # there would say the host has no mounts, which is a different and wrong answer.
    #
    # @since 1.0.0
    module Child
      # The environment a child runs with, so every tool prints the numbers a parser expects.
      #
      # @since 1.0.0
      NUMBERS = { 'LC_ALL' => 'C' }.freeze

      # The environment a child that names a path runs with, so it can write a name in the user's own alphabet.
      #
      # @since 1.0.0
      PATHS = { 'LC_ALL' => 'C.UTF-8' }.freeze

      # How long a tool is given before it is killed, in seconds. Every source these modules read answers in
      # milliseconds on a healthy host, so this is many times the slowest of them and still far inside a request.
      #
      # @since 1.0.0
      DEADLINE = 10

      # How much of a child's output is read at a time, in bytes.
      #
      # @since 1.0.0
      BYTES = 4096

      # Raised when a child overran its deadline, naming the tool, so a caller can tell a wedged tool from a host that
      # cannot answer.
      #
      # @since 1.0.0
      class TimedOut < StandardError; end

      class << self
        # Run a program whose output states numbers, and answer what it printed.
        #
        # @param command [Array<String>] The program and its arguments, run without a shell.
        # @param deadline [Numeric] Seconds to wait before killing it.
        # @return [String, nil] nil when the program cannot be started.
        # @raise [TimedOut] when the program outlives its deadline.
        # @since 1.0.0
        def run(*command, deadline: DEADLINE)
          capture(NUMBERS, command, deadline)
        end

        # Run a program whose output names paths, and answer the bytes it printed.
        #
        # The child runs under a UTF-8 locale, so a path arrives as the bytes the host keeps for it rather than as the
        # substitute a narrower locale prints. The answer is tagged binary rather than with the process's own
        # encoding, because a path is whatever bytes the host keeps for it and matching one raises `ArgumentError`
        # when the tags disagree.
        #
        # @param command [Array<String>] The program and its arguments, run without a shell.
        # @param deadline [Numeric] Seconds to wait before killing it.
        # @return [String, nil] nil when the program cannot be started.
        # @raise [TimedOut] when the program outlives its deadline.
        # @since 1.0.0
        def run_bytes(*command, deadline: DEADLINE)
          capture(PATHS, command, deadline)&.force_encoding(Encoding::BINARY)
        end

        private

        # Start the child the way this host keeps its output, and read it.
        def capture(environment, command, deadline)
          reader, pid = start(environment, command)

          collect(reader, pid, command, deadline)
        rescue SystemCallError
          reader&.close unless reader.nil? || reader.closed?

          nil
        end

        # Start the child with its output on a pipe of our own, so the wait for it can end.
        def start(environment, command)
          keeps_redirects? ? spawned(environment, command) : piped(environment, command)
        end

        def spawned(environment, command)
          reader, writer = IO.pipe

          begin
            [reader, Process.spawn(environment, *command, :out => writer, :err => File::NULL)]
          ensure
            writer.close
          end
        end

        # Start the child with a pipe of its own as its standard output, which is a start this module keeps the
        # reading end of.
        def piped(environment, command)
          reader = IO.popen([environment, *command], 'rb')

          [reader, reader.pid]
        end

        # Whether this host's `Process.spawn` keeps the redirect options it is given.
        #
        # JRuby's spawn on Windows drops them without an error: the child runs and writes its answer to the caller's
        # console, while the pipe it was handed stays empty, so a tool that answered is read as a tool that printed
        # nothing and a tool that never answers is never waited for. The interpreter offers no way to ask, so the host
        # is named here and {piped} starts its children.
        def keeps_redirects?
          !(defined?(JRUBY_VERSION) && System::OS.windows?)
        end

        # Read until the child closes its output or overruns, then reap it.
        #
        # The child is finished before the pipe is closed, because a pipe that is the child's own standard output is
        # closed by its death: closing it while a wedged child still holds it waits for the child this call has
        # already given up on.
        def collect(reader, pid, command, deadline)
          output = +''
          expiry = Process.clock_gettime(Process::CLOCK_MONOTONIC) + deadline

          loop do
            remaining = expiry - Process.clock_gettime(Process::CLOCK_MONOTONIC)
            raise TimedOut, timeout_message(command, deadline) if remaining <= 0 || !reader.wait_readable(remaining)

            chunk = reader.read_nonblock(BYTES, :exception => false)
            break if chunk.nil?
            next if chunk == :wait_readable

            output << chunk
          end

          output
        ensure
          finish(pid)
          reader.close unless reader.closed?
        end

        # Kill the child if it is still running, and reap whatever it left behind, so no process outlives its call.
        def finish(pid)
          return if Process.waitpid(pid, Process::WNOHANG)

          Process.kill('KILL', pid)
          Process.wait(pid)
        rescue Errno::ESRCH, Errno::ECHILD
          nil
        end

        def timeout_message(command, deadline)
          "#{command.first} did not answer within #{deadline} seconds, so it was killed"
        end
      end
    end
  end
end
