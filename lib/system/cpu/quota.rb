# frozen_string_literal: true

require 'system'
require 'system/helpers/cgroup'

class System
  # The two answers that read the CPU quota, beside the count and the set `CPU` already answers with. The reading
  # itself lives in {CPU::Quota}, so that {CPU}'s own body stays within the length a class may run to.
  class CPU
    # The CPU time a cgroup allows this process, as a share of one CPU.
    #
    # A container usually states a quota rather than a set: `docker run --cpus=1.5` writes a quota of 150000
    # microseconds over a period of 100000, and every process in it may then run for one and a half CPUs' worth of
    # time. The files are read on every call, as {CPU.usable} is, because a limit can be changed while a process runs.
    #
    # @api private
    # @since 2.1.0
    class Quota
      # The file version 2 states the quota and the period in, in microseconds.
      V2_FILE = 'cpu.max'

      # The two files version 1 states them in, in microseconds.
      V1_QUOTA = 'cpu.cfs_quota_us'
      V1_PERIOD = 'cpu.cfs_period_us'

      # @param adapter [CPU::Adapter] the object that answers where this host keeps its cgroups.
      def initialize(adapter)
        @adapter = adapter
      end

      # The smallest quota any cgroup in the chain from this process's own up to the root states, since a parent's
      # limit binds its children, or nil where every one of them states no limit. Version 2 is asked first, and
      # version 1 only where version 2 states nothing.
      #
      # @return [Float, nil]
      def cpus
        return unless @adapter.linux?

        from_v2 || from_v1
      end

      private

      def from_v2
        root = @adapter.cgroup_v2_root
        return unless root

        smallest(root, nil) { |directory| stated_v2(Helpers::Cgroup.read(directory, V2_FILE)) }
      end

      def from_v1
        root = @adapter.cgroup_v1_root
        return unless root

        smallest(root, 'cpu') do |directory|
          stated_v1(Helpers::Cgroup.read(directory, V1_QUOTA), Helpers::Cgroup.read(directory, V1_PERIOD))
        end
      end

      def smallest(root, controller, &)
        path = Helpers::Cgroup.path(@adapter.process_cgroups, :controller => controller)

        Helpers::Cgroup.directories(root, path).filter_map(&).min
      end

      # `"<quota> <period>"` in microseconds, or `"max <period>"` for no limit.
      def stated_v2(text)
        quota, period = text.to_s.split
        return if quota.nil? || quota == 'max'

        share(Helpers::Numbers.integer(quota), Helpers::Numbers.integer(period))
      end

      # Version 1 states no limit as -1, which is not a figure this can divide.
      def stated_v1(quota, period)
        share(Helpers::Numbers.integer(quota), Helpers::Numbers.integer(period))
      end

      # A period of zero would divide by it, and a file stating something other than a whole number states no figure
      # at all. A quota of zero is a limit this process is held to rather than no limit, and answers 0.
      def share(quota, period)
        return unless quota && period && quota >= 0 && period.positive?

        quota.to_f / period
      end
    end

    class << self
      # The CPU time this process is allowed, as a share of one CPU, where a cgroup states one. `docker run --cpus=1.5`
      # answers 1.5, and a host with no quota set, or a host that is not Linux, answers nil. The files are read on
      # every call, because a limit can be changed while a process runs; that costs a few file reads, microseconds,
      # rather than the tenth of a microsecond a kept answer costs.
      #
      # This is a share of time rather than a set of CPUs, so it is smaller than {count} and may be smaller or larger
      # than {usable}, which is the set the process may run on. A caller sizing a pool wants {available}.
      #
      # @return [Float, nil]
      # @since 2.1.0
      def quota
        Quota.new(adapter).cpus
      end

      # The number of workers a process should size a pool from: {quota} rounded up, since a program given 1.5 CPUs
      # runs two workers without either being starved, and never above {usable}, since a quota does not widen the set
      # of CPUs the process may run on, and never below one. With no quota it is {usable}.
      #
      # @return [Integer]
      # @raise [UnknownCount] when neither this process's own limit nor {count} can answer.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 2.1.0
      def available
        limited = quota
        return usable unless limited

        limited.ceil.clamp(1, usable)
      end
    end
  end
end
