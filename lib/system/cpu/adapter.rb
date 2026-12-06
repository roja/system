# frozen_string_literal: true

require 'system'

class System
  class CPU
    # The platform facts {CPU.count} consults, one method per source. The default reads the real host; a spec
    # replaces it with one whose answers it chooses, so every path is exercised on every runner.
    #
    # A source answers nil rather than raising when this host cannot provide it, and {CPU.count} then moves on.
    #
    # @since 0.2.0
    class Adapter
      # Where a Linux host lists its processors.
      PROCESSOR_INFO = '/proc/cpuinfo'

      # The number of CPUs the C library reports, which is a syscall with no child process.
      #
      # @return [Integer, nil] nil on an interpreter without a usable `Etc`.
      def nprocessors
        require 'etc'

        Etc.nprocessors
      rescue LoadError, StandardError
        nil
      end

      # The number of processors the JVM reports, which is the count JRuby callers already got.
      #
      # @return [Integer, nil]
      def java_processors
        return unless System::Ruby.java?

        Java::Java.lang.Runtime.getRuntime.availableProcessors
      rescue StandardError
        nil
      end

      # The contents of `/proc/cpuinfo`, on a host that has one.
      #
      # @return [String, nil]
      def proc_cpuinfo
        File.read(PROCESSOR_INFO) if File.exist?(PROCESSOR_INFO)
      end

      # What `sysctl -n hw.ncpu` prints on a UNIX host, read without a shell.
      #
      # @return [String, nil]
      def sysctl
        IO.popen(['sysctl', '-n', 'hw.ncpu'], :err => File::NULL, &:read)
      rescue SystemCallError
        nil
      end

      # The `NUMBER_OF_PROCESSORS` variable Windows sets for every process.
      #
      # @return [String, nil]
      def number_of_processors
        ENV['NUMBER_OF_PROCESSORS']
      end

      # Whether this host has `sysctl`, which Windows does not.
      #
      # @return [true, false]
      def unix?
        System::OS.unix?
      end
    end
  end
end
