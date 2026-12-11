# frozen_string_literal: true

require 'system'

class System
  class CPU
    # One core of the CPU this process runs on.
    #
    # What a core can state is the platform's fact rather than this library's. Linux lists every core, with the
    # kernel's own index, the physical core it belongs to and a live speed. Windows states no list and no topology, but
    # names each processor in its `Processor Information` counter set, so a core there answers its position in that
    # order and the reading the processor states. macOS states counts and per-socket facts and no per-core figure, so a
    # core there answers its position in the list and nothing more: a package figure divided by the cores would be a
    # guessed number, which this library does not answer.
    #
    # A core answers no cache. All three platforms keep a cache per sharing group or per socket rather than per core,
    # so a cache here would be an answer about a group of cores.
    #
    # @since 2.0.0
    class Core
      # The kernel's index for this core, or its position in the list where the platform states no index. On Windows
      # that position is the place the host's `(NUMA node, index)` pairs sort to, which is the order Windows itself
      # numbers its processors in.
      #
      # @return [Integer]
      attr_reader :index

      # The physical core this logical core belongs to, as the kernel numbers it.
      #
      # @return [Integer, nil] nil on macOS and Windows, which state no per-core topology.
      attr_reader :core_id

      # The package this core sits in, as the kernel numbers it.
      #
      # @return [Integer, nil] nil on macOS and Windows, which state no per-core topology.
      attr_reader :physical_id

      # This core's speed in MHz, as the platform states it and therefore as a live figure rather than a fixed rating.
      # Linux states it on the core's own line of `/proc/cpuinfo`, and Windows as the `Processor Frequency` counter of
      # the processor this core sits on, which is read when the list is built: an answer moves with the host's load,
      # and not with anything the caller does.
      #
      # A rating is not a substitute: this library's own host read 2893.875 MHz while the platform stated 2300 as its
      # maximum, so a caller comparing a speed with a rating is comparing two different things.
      #
      # @return [Float, nil] nil on macOS, which states a speed for the package and none for a core, and on a host
      #   whose counter set cannot be read.
      attr_reader :mhz

      def initialize(index:, core_id: nil, physical_id: nil, mhz: nil)
        @index = index
        @core_id = core_id
        @physical_id = physical_id
        @mhz = mhz
        freeze
      end
    end
  end
end
