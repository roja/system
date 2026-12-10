# frozen_string_literal: true

require 'spec_helper'

# What `CPU.cores` promises is a platform's fact rather than this library's: Linux lists every core with the kernel's
# own index, the physical core it belongs to and a live speed; macOS and Windows state counts and per-socket facts and
# no list, so a core there answers its position and nothing more. The examples below present each of those hosts by
# fixture, so all three shapes are asserted on whichever operating system the suite runs on, and then read one live
# host beside them.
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

  # A core is one row of the file, and a core the host does not state is not invented: the two platforms without a
  # list keep no per-core topology, so those answers are nil with the platform named on the method.
  it 'answers its position, and no topology, where the host states no list' do
    present(:number_of_processors => '8')

    cores = System::CPU.cores

    expect(cores.length).to eq(8)
    expect(cores.map(&:index)).to eq((0...8).to_a)
    expect(cores.map(&:core_id)).to all(be_nil)
    expect(cores.map(&:physical_id)).to all(be_nil)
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
