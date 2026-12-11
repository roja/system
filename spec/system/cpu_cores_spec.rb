# frozen_string_literal: true

require 'spec_helper'

# What `CPU.cores` promises is a platform's fact rather than this library's: Linux lists every core with the kernel's
# own index, the physical core it belongs to and a live speed; Windows states no list and no topology, but names each
# processor in its `Processor Information` counter set, so a core there answers its position and that processor's
# reading; macOS states counts and per-socket facts and no per-core figure, so a core there answers its position and
# nothing more. The examples below present each of those hosts by fixture, so all three shapes are asserted on whichever
# operating system the suite runs on, and then read one live host beside them.
RSpec.describe 'System::CPU.cores' do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'cpu', name).read
  end

  def present(answers = {})
    System::CPU.adapter = CpuFixtureAdapter.new(answers)
  end

  after { System::CPU.adapter = System::CPU::Adapter.new }

  # The captured `/proc/cpuinfo` is the first four processor blocks of a 48-core host, so the list is those four.
  it 'answers one core for each processor block the kernel lists' do
    present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

    cores = System::CPU.cores

    expect(cores.length).to eq(4)
    expect(cores.map(&:index)).to eq([0, 1, 2, 3])
  end

  # The identifiers are the kernel's, so a caller sizing work by physical core gets the topology rather than a
  # position. On the captured host every block states both.
  it 'answers the physical core and package the kernel states' do
    present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

    core = System::CPU.cores.first

    expect(core.physical_id).to eq(0)
    expect(core.core_id).to eq(0)
  end

  # A speed is a live figure, so it is read as the kernel states it and not as a fixed rating.
  it 'answers the speed the kernel states for that core' do
    present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

    expect(System::CPU.cores.first.mhz).to be_within(0.001).of(2894.402)
  end

  # Windows states a processor's present speed through its `Processor Information` counter set, which names each
  # processor as a `(NUMA node, index)` pair and reads it as a frequency in MHz. The captured pass below holds those
  # pairs out of the order the host numbers them and the set's `_Total` beside them, so the example says both which
  # field is a processor's and where that processor sits in the list.
  it 'answers the counter reading for each processor a Windows host names' do
    present(:unix => false, :number_of_processors => '4',
            :processor_frequency => fixture('windows_processor_information.txt'))

    cores = System::CPU.cores

    expect(cores.map(&:index)).to eq([0, 1, 2, 3])
    expect(cores.map(&:mhz)).to eq([2793.0, 2893.0, 2494.0, 2295.0])
  end

  # A counter set that names a different number of processors from the host's count is a finding rather than something
  # to trim: a virtual machine or a hotplug moves one figure and not the other, and a list built from either one in
  # silence would put a reading on a core it does not belong to.
  it 'refuses a counter set naming a number of processors the count does not' do
    present(:unix => false, :number_of_processors => '5',
            :processor_frequency => fixture('windows_processor_information.txt'))

    expect { System::CPU.cores }.to raise_error(System::CPU::MismatchedCores) do |error|
      expect(error.message).to include('4 processors', 'counts 5')
    end
  end

  # A host whose counter set will not open states no speed: Windows whose counters are named in another language, a
  # host whose performance counters are switched off, and the one interpreter whose children cannot be read. The list is
  # still answered, without speeds, rather than raised over or filled with a package figure divided by the cores.
  it 'answers the list without speeds where the counter set states nothing' do
    present(:unix => false, :number_of_processors => '4')

    cores = System::CPU.cores

    expect(cores.length).to eq(4)
    expect(cores.map(&:mhz)).to all(be_nil)
  end

  # One `typeperf` pass answers the list and every speed in it, and the count still starts no child process: a caller
  # who asks for one number does not pay for a list. This adapter raises on a second pass, so the example fails rather
  # than measuring what a caller would be billed for.
  it 'reads the counter set once for the list and never for the count' do
    adapter = System::CPU.adapter = SingleCounterAdapter.new(
      :unix => false,
      :number_of_processors => '4',
      :processor_frequency => fixture('windows_processor_information.txt')
    )

    expect(System::CPU.count).to eq(4)
    expect(adapter.asked).not_to include(:processor_frequency)

    expect(System::CPU.cores.map(&:mhz)).to eq([2793.0, 2893.0, 2494.0, 2295.0])
    expect(adapter.asked.count(:processor_frequency)).to eq(1)
  end

  # A core is one row of the file, and a core the host does not state is not invented: the two platforms without a
  # list keep no per-core topology, so those answers are nil with the platform named on the method.
  it 'answers its position, and no topology, where the host states no list' do
    adapter = present(:number_of_processors => '8')

    cores = System::CPU.cores

    expect(cores.length).to eq(8)
    expect(cores.map(&:index)).to eq((0...8).to_a)
    expect(cores.map(&:core_id)).to all(be_nil)
    expect(cores.map(&:physical_id)).to all(be_nil)
    expect(cores.map(&:mhz)).to all(be_nil)
    expect(adapter.asked).not_to include(:processor_frequency)
  end

  # The whole point of deriving the list from the text `count` already read: a caller who asks for both pays one read
  # of a file that is generated per read rather than served from the page cache. This adapter raises on a second ask,
  # so the example fails rather than measuring.
  it 'reads /proc/cpuinfo once for both the count and the list' do
    System::CPU.adapter = SingleReadAdapter.new(
      :proc_cpuinfo => fixture('proc_cpuinfo_linux.txt')
    )

    expect(System::CPU.count).to eq(4)
    expect(System::CPU.cores.length).to eq(4)
  end

  it 'reads /proc/cpuinfo once when the list is asked for first' do
    System::CPU.adapter = SingleReadAdapter.new(
      :proc_cpuinfo => fixture('proc_cpuinfo_linux.txt')
    )

    expect(System::CPU.cores.length).to eq(4)
    expect(System::CPU.count).to eq(4)
  end

  # A caller who wants one number must not pay for a list, so nothing on the count path builds cores.
  it 'builds no list for a caller who asks only for the count' do
    present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

    expect(System::CPU.count).to eq(4)
    expect(System::CPU.instance_variable_get(:@cores)).to be_nil
  end

  # Replacing the adapter presents another host, so the list of the last one goes with the memo of the count.
  it 'forgets the list when another host is presented' do
    present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))
    expect(System::CPU.cores.length).to eq(4)

    present(:number_of_processors => '8')

    expect(System::CPU.cores.length).to eq(8)
  end

  # The list is the live host's when nothing is presented, and every identifier it answers is the platform's own.
  it 'agrees with the count this host reports' do
    skip 'this host states no count' unless System::CPU.respond_to?(:count)

    expect(System::CPU.cores.length).to eq(System::CPU.count)
  end
end
