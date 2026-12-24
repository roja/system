# frozen_string_literal: true

require 'system'

class System
  # The physical core count the CPU counts beside {CPU.count}.
  class CPU
    # The platform facts the physical core count needs beyond the `/proc/cpuinfo` text: one CPU's sysfs topology,
    # the UNIX key a Mac or a BSD states the count under, and the Windows query that sums the sockets. They sit in a
    # module rather than in {Adapter} so that `Adapter`'s own body stays within the length a class may run to.
    #
    # @api private
    # @since 2.1.0
    module TopologyFacts
      # Where a Linux host keeps one directory of topology facts for each CPU it has.
      CPU_TOPOLOGY = '/sys/devices/system/cpu'

      # The Windows query for the physical cores installed: each socket's `NumberOfCores`, summed. It is stated per
      # socket, so the socket count alone would undercount a multi-socket host and the logical processor count would
      # count the hardware threads a socket presents.
      WINDOWS_PHYSICAL = '(Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfCores -Sum).Sum'

      # The keys a UNIX host states its physical core count under, in the order they are tried: macOS states
      # `hw.physicalcpu` and FreeBSD `kern.smp.cores`. Linux states neither, and states its topology another way.
      PHYSICAL_SYSCTL = %w[hw.physicalcpu kern.smp.cores].freeze

      # The `(physical package, core)` pair a Linux host states for one CPU, from that CPU's own sysfs directory,
      # which is where a kernel that writes neither field into `/proc/cpuinfo` writes the same two identifiers. A
      # host that keeps no such directory, or names no topology there, answers nil, and so does every host that is
      # not Linux.
      #
      # @param index [Integer] the CPU the kernel numbers.
      # @return [Array(Integer, Integer), nil]
      def cpu_topology(index)
        return unless System::OS.linux?

        directory = File.join(CPU_TOPOLOGY, "cpu#{index}", 'topology')

        [Integer(File.read(File.join(directory, 'physical_package_id'))),
         Integer(File.read(File.join(directory, 'core_id')))]
      rescue SystemCallError, ArgumentError
        nil
      end

      # What the UNIX key that states this host's physical core count prints: `hw.physicalcpu` on macOS and
      # `kern.smp.cores` on FreeBSD. The key is asked in turn, and a key a host does not keep fails rather than
      # printing a figure. Windows has no sysctl, so it is not asked there.
      #
      # @return [String, nil]
      def physical_sysctl
        return unless unix?

        PHYSICAL_SYSCTL.each do |key|
          answer = Helpers::Child.run('sysctl', '-n', key)
          return answer if answer&.match?(/\d/)
        end
        nil
      end

      # The query that reads the physical cores a Windows host installs, summed over its sockets.
      #
      # @return [String, nil]
      def windows_physical
        return unless System::OS.windows?

        Helpers::Powershell.run(WINDOWS_PHYSICAL)
      end
    end
  end
end
