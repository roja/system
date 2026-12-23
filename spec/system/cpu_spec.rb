# frozen_string_literal: true

require 'spec_helper'

# The captured answers live in spec/fixtures/cpu: `proc_cpuinfo_linux.txt` is the first four processor blocks of a
# `/proc/cpuinfo` captured on a 48-core AMD EPYC Linux host, `sys_cpu_present.txt` is that host's
# `/sys/devices/system/cpu/present`, and `sysctl_hw_ncpu.txt` is what `sysctl -n hw.ncpu` printed on an 18-core macOS
# arm64 host.
RSpec.describe System::CPU do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'cpu', name).read
  end

  # Every other source answers nil where this host cannot provide it, and /proc/cpuinfo was the one that raised at a
  # process that may not read it, which is a container's default.
  describe 'the adapter' do
    it 'answers nil where /proc/cpuinfo cannot be read' do
      path = System::CPU::Adapter::PROCESSOR_INFO

      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with(path).and_return(true)
      allow(File).to receive(:read).and_call_original
      allow(File).to receive(:read).with(path).and_raise(Errno::EACCES)

      expect(System::CPU::Adapter.new.proc_cpuinfo).to be_nil
    end

    # The other half of that source: on a host that has the file and may read it, the answer is what the file holds.
    # Every example that reaches the count presents a host instead, so this read is the one the suite never takes.
    it 'answers what /proc/cpuinfo holds where the host has one' do
      path = System::CPU::Adapter::PROCESSOR_INFO
      content = "processor\t: 0\nprocessor\t: 1\n"

      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with(path).and_return(true)
      allow(File).to receive(:read).and_call_original
      allow(File).to receive(:read).with(path).and_return(content)

      expect(System::CPU::Adapter.new.proc_cpuinfo).to eq(content)
    end

    # The one source that is a library call rather than a file, and the one `usable` reads before the installed count.
    # An adapter answering nil here would answer the host's total on every host instead, so a process pinned to fewer
    # CPUs would size its pools from hardware it may not use, and no example would say so.
    it 'answers the count the C library reports' do
      require 'etc'

      allow(Etc).to receive(:nprocessors).and_return(7)

      expect(System::CPU::Adapter.new.nprocessors).to eq(7)
    end
  end

  describe '.count' do
    # Callers put the answer in a numeric setting (a thread pool size, a ratio) without checking it, so it has to
    # be a positive Integer on every supported host rather than an exception or a guessed 1.
    it 'counts the CPUs as a positive Integer' do
      expect(described_class.count).to be_a(Integer).and be > 0
    end

    # Every fact `count` can consult, answered by the example rather than by the runner, so each platform path is
    # asserted on every operating system instead of assumed from the one the suite happens to run on.
    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = CpuFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # The count is the installed CPUs, which is what the host itself reports about its hardware, and /proc/cpuinfo
      # is the host stating it in full.
      it 'counts the processor lines in /proc/cpuinfo, before every other path' do
        present(:nprocessors => 2,
                :java_processors => 12,
                :proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'),
                :sysctl => fixture('sysctl_hw_ncpu.txt'),
                :number_of_processors => '16')

        expect(described_class.count).to eq(4)
      end

      # Some Linux kernels describe the CPUs without a `processor` line (arm64 does), and the count then has to come
      # from somewhere else rather than from the zero lines the file holds.
      it 'moves on when /proc/cpuinfo holds no processor line' do
        present(:proc_cpuinfo => fixture('proc_cpuinfo_linux_no_processor_line.txt'),
                :sysctl => fixture('sysctl_hw_ncpu.txt'))

        expect(described_class.count).to eq(18)
      end

      # A kernel that lists its CPUs without a `processor` line still states which CPUs it has, as the set of numbers
      # and ranges `/sys/devices/system/cpu/present` holds, and that is the count rather than the next host's guess.
      it 'counts the CPUs the kernel lists as present when /proc/cpuinfo names none' do
        present(:proc_cpuinfo => fixture('proc_cpuinfo_linux_no_processor_line.txt'),
                :present_cpus => fixture('sys_cpu_present.txt'))

        expect(described_class.count).to eq(48)
      end

      # The list states ranges and single numbers in one set, which is what a host with CPUs disabled writes.
      it 'adds up a present list that states ranges and single numbers' do
        present(:proc_cpuinfo => fixture('proc_cpuinfo_linux_no_processor_line.txt'), :present_cpus => '0-3,8-11,20')

        expect(described_class.count).to eq(9)
      end

      # Windows has no sysctl, so the environment variable is the answer there and no child process is started.
      it 'counts NUMBER_OF_PROCESSORS on Windows, without asking for sysctl' do
        adapter = present(:unix => false, :number_of_processors => '16')

        expect(described_class.count).to eq(16)
        expect(adapter.asked).not_to include(:sysctl)
      end

      # JRuby's own answer is the processors its JVM may use, which is the last resort on a host that describes its
      # hardware nowhere the gem reads.
      it 'counts the Java processors on JRuby when no host path answers' do
        present(:java_processors => 12)

        expect(described_class.count).to eq(12)
      end

      # `sysctl -n` prints the number alone, but the same key printed with its name is what the tool answers to a
      # caller who ran it another way, and the count still reads the number out rather than answering zero.
      it 'reads a count out of a line that carries the key as well' do
        present(:sysctl => fixture('sysctl_hw_ncpu_with_key.txt'))

        expect(described_class.count).to eq(18)
      end

      # Windows states the count in an environment variable, and a variable holding something else is no answer. A
      # number followed by text is the case that separates refusing the value from reading its digits: `'16 cpus'.to_i`
      # answers 16, which is a guessed count a caller puts straight into a pool size.
      it 'ignores an environment variable that is not a number' do
        present(:unix => false, :number_of_processors => 'unknown')
        expect { described_class.count }.to raise_error(System::CPU::UnknownCount)

        present(:unix => false, :number_of_processors => '16 cpus')
        expect { described_class.count }.to raise_error(System::CPU::UnknownCount)
      end

      # A count this host cannot determine is not a guessed 1, and the message says what was tried.
      it 'raises UnknownCount naming every path it tried when nothing answers' do
        present
        paths = ['/proc/cpuinfo', '/sys/devices/system/cpu/present', 'sysctl -n hw.ncpu', 'NUMBER_OF_PROCESSORS',
                 'Runtime.availableProcessors']

        expect { described_class.count }.to raise_error(System::CPU::UnknownCount) do |error|
          expect(paths.reject { |path| error.message.include?(path) }).to be_empty
        end
      end

      # The installed count changes only on CPU hotplug, and the memo is what keeps the second call at the latency the
      # fast-path claim is measured against.
      it 'answers from the memo on the second call' do
        adapter = present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

        2.times { described_class.count }

        expect(adapter.asked).to eq([:proc_cpuinfo])
      end

      # The memo is `count`'s own, and it is the only one on a host that states no `/proc` file: there the answer comes
      # from a tool, and nothing below the count keeps what the tool said, so this is the example that notices the memo
      # going rather than the read a level down answering twice.
      it 'answers from the memo where the host states no /proc file' do
        adapter = present(:sysctl => '12')

        2.times { expect(described_class.count).to eq(12) }

        expect(adapter.asked.count(:sysctl)).to eq(1)
      end

      # A different adapter means a different host, which is what the fixture examples above rely on.
      it 'answers afresh once another adapter is presented' do
        present(:sysctl => '18')
        expect(described_class.count).to eq(18)

        present(:sysctl => '4')
        expect(described_class.count).to eq(4)
      end
    end
  end

  # The name a machine is answered by, whichever spelling its platform states for it. The table is written out here
  # rather than read from the library, so a change to the library's own table has to make the same change here.
  describe '.architecture' do
    before { described_class.adapter = described_class::Adapter.new }
    after { described_class.adapter = described_class::Adapter.new }

    def presented(answers = {})
      described_class.adapter = CpuFixtureAdapter.new(answers)
    end

    # Every spelling the platforms state, and every Windows code in the table, answered through a presented host so
    # each one is exercised on every runner rather than only on the platform that states it.
    it 'answers the architecture each machine name stands for' do
      {
        { :machine => 'x86_64' } => :x86_64,
        { :machine => 'amd64' } => :x86_64,
        { :machine => 'AMD64' } => :x86_64,
        { :machine => 'x64' } => :x86_64,
        { :windows_architecture => 9 } => :x86_64,
        { :machine => 'aarch64' } => :arm64,
        { :machine => 'arm64' } => :arm64,
        { :machine => 'ARM64' } => :arm64,
        { :windows_architecture => 12 } => :arm64,
        { :machine => 'i386' } => :x86,
        { :machine => 'i486' } => :x86,
        { :machine => 'i586' } => :x86,
        { :machine => 'i686' } => :x86,
        { :machine => 'x86' } => :x86,
        { :windows_architecture => 0 } => :x86,
        { :machine => 'armv6l' } => :arm,
        { :machine => 'armv7l' } => :arm,
        { :machine => 'arm' } => :arm,
        { :windows_architecture => 5 } => :arm,
        { :machine => 'riscv64' } => :riscv64,
        { :machine => '' } => nil,
        { :machine => nil } => nil,
        { :windows_architecture => 7 } => nil
      }.each do |answers, expected|
        presented(answers)

        expect(described_class.architecture).to eq(expected), "for #{answers.inspect}"
      end
    end

    # An x86_64 Ruby under Rosetta is told by `uname` that it is on x86_64, which is the interpreter rather than the
    # machine. The sysctl names the hardware, and it answers first.
    it 'answers arm64 on a Mac whose hardware is Apple silicon, whatever uname says' do
      presented(:apple_silicon => '1', :machine => 'x86_64')

      expect(described_class.architecture).to eq(:arm64)
    end

    # An Intel Mac has no such key, and the tool fails rather than printing a figure, so the machine name answers.
    it 'falls back to uname on a Mac that states no hw.optional.arm64' do
      presented(:apple_silicon => nil, :machine => 'x86_64')

      expect(described_class.architecture).to eq(:x86_64)
    end

    # The machine does not change while a process runs, so a second call costs nothing and asks the platform nothing.
    it 'asks the platform once' do
      adapter = presented(:machine => 'aarch64')

      2.times { expect(described_class.architecture).to eq(:arm64) }

      expect(adapter.asked).to eq(%i[apple_silicon machine])
    end

    # A different adapter presents a different host, so the memo the old one kept does not answer for the new one.
    it 'answers afresh once another adapter is presented' do
      presented(:machine => 'aarch64')
      expect(described_class.architecture).to eq(:arm64)

      presented(:machine => 'x86_64')
      expect(described_class.architecture).to eq(:x86_64)
    end
  end

  # The fixtures prove the parsers. This proves the real adapter reaches the source the host actually has, which no
  # fixture example can: an adapter that never read its file would pass every one of them.
  describe 'the source this host answers from' do
    after { described_class.adapter = described_class::Adapter.new }

    def recording_adapter
      adapter = described_class::Adapter.new
      %i[proc_cpuinfo sysctl number_of_processors java_processors nprocessors].each do |source|
        allow(adapter).to receive(source).and_call_original
      end
      described_class.adapter = adapter
      adapter
    end

    it 'asks the source this host has' do
      adapter = recording_adapter
      expected = if System::OS.linux?
                   :proc_cpuinfo
                 elsif System::OS.unix?
                   :sysctl
                 else
                   :number_of_processors
                 end

      expect(described_class.count).to be > 0
      expect(adapter).to have_received(expected)
    end

    it 'runs no child process for the count where the kernel states it in a file' do
      skip 'only Linux states its processors in a file' unless System::OS.linux?

      adapter = recording_adapter

      expect(described_class.count).to be > 0
      expect(adapter).not_to have_received(:sysctl)
    end

    it 'asks the C library for the usable count, which is the affinity mask' do
      adapter = recording_adapter

      expect(described_class.usable).to be > 0
      expect(adapter).to have_received(:nprocessors)
    end
  end

  # The figure a thread pool should be sized from: what this process may use, which is fewer than the installed count
  # whenever something pinned it to a subset of the CPUs.
  describe '.usable' do
    it 'answers a positive Integer no greater than the installed count' do
      expect(described_class.usable).to be_a(Integer).and be > 0
      expect(described_class.usable).to be <= described_class.count
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = CpuFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      it 'answers the CPUs this process may use, which is fewer than the installed ones' do
        present(:nprocessors => 2, :proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

        expect(described_class.count).to eq(4)
        expect(described_class.usable).to eq(2)
      end

      # `taskset`, `docker run --cpuset-cpus` and a cgroup update all move a running process, so the figure cannot be
      # kept from the first call the way the installed count is.
      it 'reads the process limit on every call, so a pin applied later shows' do
        adapter = present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))
        allow(adapter).to receive(:nprocessors).and_return(4, 1)

        expect(described_class.usable).to eq(4)
        expect(described_class.usable).to eq(1)
        expect(described_class.count).to eq(4)
      end

      # On a host that states no limit of its own, a process may use every CPU the host installed.
      it 'falls back to the installed count when the host states no limit' do
        present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

        expect(described_class.usable).to eq(4)
      end
    end
  end
end
