# frozen_string_literal: true

require 'system'

class System
  class CPU
    # The platform facts {CPU.count} consults, one method per source. The default reads the real host; a spec
    # replaces it with one whose answers it chooses, so every path is exercised on every runner.
    #
    # A source answers nil rather than raising when this host cannot provide it, and {CPU.count} then moves on.
    #
    # @since 1.0.0
    class Adapter
      # Where a Linux host lists its processors.
      PROCESSOR_INFO = '/proc/cpuinfo'

      # Where a Linux host lists which of them it has, as a set of numbers and ranges (`0-3,8-11`).
      PRESENT_CPUS = '/sys/devices/system/cpu/present'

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
      rescue SystemCallError
        nil
      end

      # The CPUs this host has, as the kernel lists them, on a host that keeps that list.
      #
      # @return [String, nil]
      def present_cpus
        File.read(PRESENT_CPUS) if File.exist?(PRESENT_CPUS)
      rescue SystemCallError
        nil
      end

      # What `sysctl -n hw.ncpu` prints on a UNIX host, read without a shell.
      #
      # @return [String, nil]
      def sysctl
        Helpers::Child.run('sysctl', '-n', 'hw.ncpu')
      end

      # The `NUMBER_OF_PROCESSORS` variable Windows sets for every process.
      #
      # @return [String, nil]
      def number_of_processors
        ENV.fetch('NUMBER_OF_PROCESSORS', nil)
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
