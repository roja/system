# frozen_string_literal: true

require 'system'

class System
  # The physical core count {CPU.count} does not answer, counted from the topology its platform states.
  class CPU
    # The physical core count, kept beside {CPU.count} so that `CPU`'s own body stays within the length a class may
    # run to. The methods here are included into `CPU`'s singleton, where they reach the `/proc/cpuinfo` it has
    # already read and the count it already answered.
    #
    # @api private
    # @since 2.1.0
    module Physical
      private

      # The physical cores, counted once each across sockets and hardware threads. Every route answers nil where this
      # platform states none, and the next is asked.
      def probe_physical
        from_core_pairs || from_cpu_topology || from_physical_sysctl || from_windows_physical
      end

      # The distinct `(physical id, core id)` pairs `/proc/cpuinfo` states. A core id is unique only within its
      # socket, so the pair is what identifies a core; any block that states neither field (which arm64 kernels do)
      # leaves the file unable to answer, rather than answering the pairs the other blocks happen to hold.
      def from_core_pairs
        text = cpuinfo
        return unless text

        blocks = text.split(/\n\s*\n/).map(&:strip).reject(&:empty?)
        pairs = blocks.map { |block| [integer_in(block, 'physical id'), integer_in(block, 'core id')] }
        return if pairs.empty? || pairs.any? { |pair| pair.include?(nil) }

        pairs.uniq.length
      end

      # Where `/proc/cpuinfo` names no core, each CPU's own directory under sysfs states the same two identifiers.
      # Every CPU must state them, or the host states no count this library can read. Only a Linux host keeps such a
      # tree, and only there is it asked.
      def from_cpu_topology
        return unless adapter.linux?

        pairs = Array.new(count) { |index| adapter.cpu_topology(index) }
        pairs.uniq.length if pairs.none?(&:nil?)
      rescue UnknownCount
        nil
      end

      # macOS states the cores as `hw.physicalcpu` and FreeBSD as `kern.smp.cores`.
      def from_physical_sysctl
        answer = adapter.physical_sysctl
        answer && positive(answer[/\d+/].to_i)
      end

      # Windows states the cores per socket as `NumberOfCores`, so the sockets are summed.
      def from_windows_physical
        answer = adapter.windows_physical
        answer && positive(answer[/\d+/].to_i)
      end
    end

    class << self
      include Physical
    end
  end
end
