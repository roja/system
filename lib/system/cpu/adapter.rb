# frozen_string_literal: true

require 'system'
require 'system/cpu/topology_facts'

class System
  class CPU
    # The platform facts whether this process is translated needs: whether this host is a Mac or Windows, the one
    # sysctl a Mac states it with, and the architecture this Ruby was built for, which Windows compares with the
    # machine. They sit in a module rather than in {Adapter} for the same reason the cgroup facts do, and because the
    # answer is kept in the adapter that includes them.
    #
    # @api private
    # @since 2.1.0
    module TranslationFacts
      # Whether this is a Mac, which is the one host that states whether the running process is translated.
      #
      # @return [true, false]
      def mac?
        System::OS.osx? || System::OS.darwin?
      end

      # Whether this host is Windows, which is the other host that can tell a translated process from a native one.
      #
      # @return [true, false]
      def windows?
        System::OS.windows?
      end

      # What `sysctl -n sysctl.proc_translated` prints on a Mac: `1` where this process runs under Rosetta 2 and `0`
      # where it runs natively. An Intel Mac has no such key, and the tool fails rather than printing a figure. A
      # child started by a translated process is translated too, because macOS hands it the architecture of its
      # parent, so this answers for the process rather than for the tool.
      #
      # @return [String, nil] nil on a host that keeps no such key, which is every host but a Mac.
      def proc_translated
        return unless mac?

        Helpers::Child.run('sysctl', '-n', 'sysctl.proc_translated')
      end

      # The architecture this Ruby was built for, as `RbConfig` names it. It is not the machine, which is what
      # {architecture} answers, so the two differing is how Windows on Arm says this interpreter is emulated.
      #
      # @return [String, nil]
      def host_cpu
        RbConfig::CONFIG['host_cpu']
      end

      # Whether this process runs under the platform's translation of another architecture.
      #
      # A Mac states it through `sysctl.proc_translated`, and the answer is kept, because a process does not start or
      # stop being translated while it runs. It is kept here rather than on {CPU} so that handing this adapter's
      # answers to {CPU.adapter=} hands the memo over with them.
      #
      # @return [true, false, nil]
      # @since 2.1.0
      def translated?
        return @translated if @translated_known

        @translated_known = true
        @translated = emulated?
      end

      private

      # A Mac states it itself; Windows answers from its machine and this Ruby's own, where a process built for x86
      # or x64 on an ARM64 machine is the one Windows translates; and every other host states nothing this reads, so
      # it answers nil rather than a false the platform never said.
      def emulated?
        if mac?
          proc_translated.to_s.strip == '1'
        elsif windows?
          architecture == :arm64 && %i[x86 x86_64].include?(Adapter.name_for(host_cpu))
        end
      end
    end

    # The platform facts a cgroup read needs: whether this host keeps one, which cgroup this process is in, and where
    # each version of the hierarchy is mounted. They sit in a module rather than in {Adapter} because the quota reader
    # asks for them, and because {Adapter} is already at the length a class may run to.
    #
    # @api private
    # @since 2.1.0
    module CgroupFacts
      # Where a Linux host states which cgroup this process is in, one line per hierarchy.
      SELF_CGROUP = '/proc/self/cgroup'

      # Where a version 2 host keeps the cgroup hierarchy, and where a version 1 host keeps the one the CPU controller
      # is in: the combined `cpu,cpuacct` mount, or the `cpu` mount on a host that keeps the two apart.
      CGROUP_V2 = '/sys/fs/cgroup'
      CGROUP_V1 = '/sys/fs/cgroup/cpu,cpuacct'
      CGROUP_V1_ALONE = '/sys/fs/cgroup/cpu'

      # Whether this host is Linux, which is the one platform that states a cgroup CPU quota. Every other host answers
      # nil rather than reading a tree it does not keep.
      #
      # @return [true, false]
      # @since 2.1.0
      def linux?
        System::OS.linux?
      end

      # The text of `/proc/self/cgroup`, which names the cgroup this process is in, one line per hierarchy. A host
      # that keeps no such file is a host with no cgroup, and an empty text leaves only the root to read.
      #
      # @return [String]
      # @since 2.1.0
      def process_cgroups
        File.read(SELF_CGROUP)
      rescue SystemCallError
        ''
      end

      # Where a version 2 host keeps the hierarchy.
      #
      # @return [String, nil] nil where this host keeps none.
      # @since 2.1.0
      def cgroup_v2_root
        CGROUP_V2 if File.directory?(CGROUP_V2)
      end

      # Where a version 1 host keeps the CPU controller's hierarchy: the combined `cpu,cpuacct` mount, or the `cpu`
      # mount where a host keeps the two controllers in directories of their own.
      #
      # @return [String, nil] nil where this host keeps neither.
      # @since 2.1.0
      def cgroup_v1_root
        return CGROUP_V1 if File.directory?(CGROUP_V1)

        CGROUP_V1_ALONE if File.directory?(CGROUP_V1_ALONE)
      end
    end

    # The platform facts {CPU.count} consults, one method per source. The default reads the real host; a spec
    # replaces it with one whose answers it chooses, so every path is exercised on every runner.
    #
    # A source answers nil rather than raising when this host cannot provide it, and {CPU.count} then moves on.
    #
    # @since 1.0.0
    class Adapter
      include CgroupFacts
      include TopologyFacts
      include TranslationFacts

      # The names platforms state for a machine, folded to the one name a caller compares against. The spellings differ
      # between the tools that state them: uname answers `x86_64` on Linux and `amd64` on the BSDs, macOS answers
      # `arm64`, and Windows names the same machine `AMD64`.
      MACHINES = {
        'x86_64' => :x86_64, 'amd64' => :x86_64, 'x64' => :x86_64,
        'aarch64' => :arm64, 'arm64' => :arm64,
        'i386' => :x86, 'i486' => :x86, 'i586' => :x86, 'i686' => :x86, 'x86' => :x86,
        'armv6l' => :arm, 'armv7l' => :arm, 'arm' => :arm
      }.freeze

      # The `Architecture` codes `Win32_Processor` states: 0 is x86, 5 is ARM, 9 is x64 and 12 is ARM64. A code outside
      # this set is a machine this library cannot name, and answers nil rather than the number.
      WINDOWS_MACHINES = { 0 => :x86, 5 => :arm, 9 => :x86_64, 12 => :arm64 }.freeze

      # The query that reads a Windows processor's architecture code from the first socket.
      WINDOWS_ARCHITECTURE = '(Get-CimInstance Win32_Processor).Architecture'

      # Where a Linux host lists its processors.
      PROCESSOR_INFO = '/proc/cpuinfo'

      # Where a Linux host lists which of them it has, as a set of numbers and ranges (`0-3,8-11`).
      PRESENT_CPUS = '/sys/devices/system/cpu/present'

      # The Windows counter whose reading is a processor's present speed in MHz, named with every instance of its set
      # so one pass names each processor the host has.
      PROCESSOR_FREQUENCY = '\\Processor Information(*)\\Processor Frequency'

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

      # One pass of the `Processor Information` counter set, as `typeperf` prints it under the C locale: a header
      # naming each processor's counter, then the reading of each.
      #
      # Windows states a processor's present speed through this set rather than through a `Win32_Processor` property,
      # which rates the package. The set's counter names are the platform's own words, so a Windows that names them in
      # another language has no counter by this name and prints no reading: this answers that text, and a parse of it
      # finds no processor rather than a figure.
      #
      # @return [String, nil] nil where the tool cannot be started, or where this host cannot read what a child writes.
      # @raise [Helpers::Child::TimedOut] when the tool outlives the deadline it was given.
      def processor_frequency
        Helpers::Child.run('typeperf', PROCESSOR_FREQUENCY, '-sc', '1')
      end

      # Whether this host has `sysctl`, which Windows does not.
      #
      # @return [true, false]
      def unix?
        System::OS.unix?
      end

      # What `sysctl -n hw.optional.arm64` prints on macOS: `1` on a Mac whose hardware is Apple silicon, whatever
      # interpreter is running on it. A Mac under Rosetta answers `1` here while `uname` names the translated machine,
      # which is why the machine name alone cannot answer for this host. An Intel Mac has no such key, and the tool
      # fails rather than printing a figure.
      #
      # @return [String, nil] nil on a host that has no such key, which is every host but a Mac.
      def apple_silicon
        return unless System::OS.osx? || System::OS.darwin?

        Helpers::Child.run('sysctl', '-n', 'hw.optional.arm64')
      end

      # The machine this host is, as one name a caller compares against rather than the spelling its platform uses.
      #
      # The answer is kept, because the machine does not change while a process runs. It is kept here rather than on
      # {CPU} so that handing this adapter's answers to {CPU.adapter=} hands the memo over with them: a new adapter is
      # a new host, and the reading is taken again from it.
      #
      # @return [Symbol, nil]
      # @since 2.1.0
      def architecture
        return @architecture if @architecture_known

        @architecture_known = true
        @architecture = self.class.architecture_of(self)
      end

      # The machine field of `uname`: `x86_64` on most Linux hosts, `arm64` on an M-series Mac and `amd64` on the
      # BSDs. `Etc.uname` answers without starting a child where the interpreter has it, which every full interpreter
      # does, including JRuby. An embedded build has no `Etc`, and the `uname -m` child answers there.
      #
      # @return [String, nil] nil on Windows, which states its architecture another way.
      def machine
        return if System::OS.windows?

        etc_machine || Helpers::Child.run('uname', '-m')
      end

      # The `Architecture` code the first `Win32_Processor` states: 0 x86, 5 ARM, 9 x64 and 12 ARM64. Every socket
      # is the same machine, so the first instance answers for the host. The `PROCESSOR_ARCHITECTURE` variable is not
      # read instead: an x64 process emulated on Windows on Arm is told `AMD64` there.
      #
      # @return [Integer, nil] nil on a host without Windows, or where the query prints nothing.
      def windows_architecture
        return unless System::OS.windows?

        answer = Helpers::Powershell.run(WINDOWS_ARCHITECTURE)
        integer = answer && answer[/\d+/]
        integer&.to_i
      end

      # The name a machine's stated spelling stands for, or nil where the platform stated nothing. A name this table
      # does not carry is a machine this library has no shorter name for, and it is passed through lower case.
      #
      # @param name [String, nil]
      # @return [Symbol, nil]
      def self.name_for(name)
        stated = name.to_s.strip.downcase
        return if stated.empty?

        MACHINES.fetch(stated, stated.to_sym)
      end

      # The name a Windows `Architecture` code stands for, or nil for a code outside the set.
      #
      # @param code [Integer, nil]
      # @return [Symbol, nil]
      def self.windows_name(code)
        WINDOWS_MACHINES[code]
      end

      # The machine an adapter presents, read by platform: a Mac that states Apple silicon answers `:arm64` whatever
      # its `uname` says, and every other host answers the machine its name stands for, or the Windows code's.
      # Reading it asks one source on a Mac and one on the others, so a caller that keeps the answer pays for one ask.
      #
      # @param adapter [CPU::Adapter]
      # @return [Symbol, nil]
      def self.architecture_of(adapter)
        return :arm64 if adapter.apple_silicon.to_s.strip == '1'

        name_for(adapter.machine) || windows_name(adapter.windows_architecture)
      end

      private

      # The machine `Etc` states, on an interpreter that carries it. Windows has no such structure, and an interpreter
      # without the library raises on the require.
      def etc_machine
        require 'etc'

        Etc.uname[:machine]
      rescue LoadError, StandardError, NotImplementedError
        nil
      end
    end
  end
end
