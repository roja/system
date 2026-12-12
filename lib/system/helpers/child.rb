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
    # A host whose child output cannot be read states nothing through a tool, and this module refuses rather than
    # answering an empty string that a parser would read as a tool that printed nothing. JRuby on Windows is that
    # host: its start of a child keeps no redirect option, and the pipe of the child's own that does hold the answer
    # never reports a byte of it. Every call there answers nil, the same answer a host that states nothing gives.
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
        # @return [String, nil] nil when the program cannot be started, or when this host cannot read what a child
        #   writes.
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
        # @return [String, nil] nil when the program cannot be started, or when this host cannot read what a child
        #   writes.
        # @raise [TimedOut] when the program outlives its deadline.
        # @since 1.0.0
        def run_bytes(*command, deadline: DEADLINE)
          output = capture(PATHS, command, deadline)
          output && Helpers::Text.binary(output)
        end

        private

        # Start the child with its output on a pipe of our own, so the wait for it can end.
        #
        # Every interpreter offers one of two starts. A full one runs the program itself and keeps its pid. An embedded
        # build has no `Process.spawn`, no `Kernel#system` and no `Process.kill`, and it does have `IO.popen`, which
        # takes one string and runs it through the shell. `Process.respond_to?` is what tells the two apart: it answers
        # for the method itself, where `defined?` answers nil for methods the same interpreter does have.
        def capture(environment, command, deadline)
          return nil unless reads_output?

          if Process.respond_to?(:spawn)
            spawn_capture(environment, command, deadline)
          else
            popen_capture(environment, command, deadline)
          end
        end

        # The start a full interpreter has: the program runs without a shell, under the environment the tool's output
        # needs, and the pipe the parent holds is the one its output arrives on.
        def spawn_capture(environment, command, deadline)
          reader, writer = IO.pipe

          begin
            pid = Process.spawn(environment, *command, :out => writer, :err => File::NULL)
          ensure
            writer.close
          end

          collect(reader, pid, command, deadline)
        rescue SystemCallError
          reader&.close unless reader.nil? || reader.closed?

          nil
        end

        # The start an embedded build has: one string, run by the shell, with the environment the tool needs set in
        # front of it and the error stream folded into the answer. Every argument is quoted, since the shell is what
        # splits them.
        #
        # That interpreter keeps no `Process.kill`, so a tool that overruns is not killed here: closing the pipe is the
        # only end this start can give it, and a caller still learns the tool overran from the {TimedOut}.
        #
        # The quoting above is a POSIX shell's, and a host whose shell is `cmd` reads it differently: `cmd` treats a
        # single quote as a character, so the first quoted argument arrives as `''C:'` and the command is not one it can
        # run. This start therefore answers nothing on Windows rather than handing the shell a line it mangles, and a
        # caller answers nil, which is what it answers for a host that states nothing.
        def popen_capture(environment, command, deadline)
          return nil if System::OS.windows?

          io = IO.popen("#{environment_words(environment)}#{quoted(command)} 2>&1")

          collect_popen(io, command, deadline)
        rescue SystemCallError
          nil
        end

        # The environment a tool's output needs, as the shell reads it: a name and a value, one pair at a time.
        def environment_words(environment)
          environment.map { |name, value| "#{name}=#{quote(value.to_s)} " }.join
        end

        # An argument as one word the shell reads back unchanged, quotes inside it included.
        def quoted(command)
          command.map { |argument| quote(argument.to_s) }.join(' ')
        end

        def quote(word)
          "'#{word.gsub("'") { "'\\''" }}'"
        end

        # Whether a child's output can be read on this host at all.
        #
        # On JRuby on Windows it cannot be. That interpreter's start of a child keeps none of the redirects it is
        # given, so the pipe this module reads stays empty: a tool that answered is read as a tool that printed
        # nothing. A pipe of the child's own does hold the answer, but the wait on it never reports the bytes there,
        # so that start blocks instead of answering. There is no start on that host this module can read, so it
        # refuses rather than guessing, and every caller answers nil, which is what it answers for a host that states
        # nothing.
        def reads_output?
          !(defined?(JRUBY_VERSION) && System::OS.windows?)
        end

        # Read until the child closes its output or overruns, then reap it.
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
          reader.close unless reader.closed?
          finish(pid)
        end

        # Read a shell's child until it closes its output or overruns.
        #
        # `IO.select` is the wait here, because an embedded build has neither `IO#wait_readable` nor
        # `IO#read_nonblock`; `sysread` on a pipe the select has called readable answers what is there, and raises
        # `EOFError` at the end of it.
        def collect_popen(io, command, deadline)
          output = +''
          expiry = Process.clock_gettime(Process::CLOCK_MONOTONIC) + deadline

          loop do
            remaining = expiry - Process.clock_gettime(Process::CLOCK_MONOTONIC)
            ready = remaining.positive? && IO.select([io], nil, nil, remaining)

            raise TimedOut, popen_timeout_message(command, deadline) unless ready

            output << io.sysread(BYTES)
          end
        rescue EOFError
          output
        ensure
          io.close unless io.closed?
        end

        # Kill the child if it is still running, and reap whatever it left behind, so no process outlives its call.
        def finish(pid)
          return if Process.waitpid(pid, Process::WNOHANG)

          Process.kill('KILL', pid)
          Process.wait(pid)
        rescue Errno::ESRCH, Errno::ECHILD
          nil
        end

        # The same refusal, said for a host that keeps no way to end a child it started: the wait ends, and the tool is
        # left to finish on its own.
        def popen_timeout_message(command, deadline)
          "#{command.first} did not answer within #{deadline} seconds, and is left to end on its own"
        end

        def timeout_message(command, deadline)
          "#{command.first} did not answer within #{deadline} seconds, so it was killed"
        end
      end
    end
  end
end
