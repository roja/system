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

  # The topology the captured file states, read out of that text rather than from this library: one entry per
  # processor block, keyed by the processor the kernel names, holding the physical core it belongs to and the package
  # it sits in. The capture stays the platform's own table, so an expectation here is not this library's answer
  # written down.
  def captured_topology(name)
    fixture(name).split(/\n\s*\n/).to_h do |block|
      fields = block.lines.filter_map do |line|
        field, value = line.split(':', 2)

        [field.strip, value.strip] if value
      end.to_h

      [Integer(fields.fetch('processor')), [Integer(fields.fetch('core id')), Integer(fields.fetch('physical id'))]]
    end
  end

  # A `typeperf` pass whose readings row stops before the header's last column, which is the shape a read that did not
  # finish gives. Not a captured host: the point is the shape rather than the figures.
  def short_pass
    <<~'PASS'
      "(PDH-CSV 4.0) (GMT Standard Time)(0)","\\RUNNER\Processor Information(0,0)\Processor Frequency","\\RUNNER\Processor Information(1,0)\Processor Frequency"
      "12/10/2026 21:04:11.512","2793.000000"
    PASS
  end

  # The same pass, whole, with its second column stated as words rather than a number.
  def malformed_pass
    <<~'PASS'
      "(PDH-CSV 4.0) (GMT Standard Time)(0)","\\RUNNER\Processor Information(0,0)\Processor Frequency","\\RUNNER\Processor Information(1,0)\Processor Frequency"
      "12/10/2026 21:04:11.512","2793.000000","not a number"
    PASS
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
  # position, and every block of the capture is held: a list that read the first block's two identifiers once and
  # repeated them, or that numbered the cores by position, answers the kernel's figure for one core and its own for
  # the rest. Both captures are read because the kernel's numbering is not the index in either: the first host numbers
  # its four logical cores 0, 1, 2 and 4, and the second states 4 and 28 within one package.
  it 'answers the physical core and package the kernel states for every block it lists' do
    { 'proc_cpuinfo_linux.txt' => 4, 'proc_cpuinfo_second_package.txt' => 2 }.each do |name, blocks|
      present(:proc_cpuinfo => fixture(name))

      ours = System::CPU.cores.to_h { |core| [core.index, [core.core_id, core.physical_id]] }

      expect(ours).to eq(captured_topology(name))
      expect(ours.length).to eq(blocks)
    end
  end

  # A speed is a live figure, so it is read as the kernel states it and not as a fixed rating.
  it 'answers the speed the kernel states for that core' do
    present(:proc_cpuinfo => fixture('proc_cpuinfo_linux.txt'))

    expect(System::CPU.cores.first.mhz).to be_within(0.001).of(2894.402)
  end

  # The package is not the core's number: the kernel numbers the physical cores across the packages a host has, so a
  # second package starts at a number of its own. An answer that swaps the two reads the same wherever a core's first
  # number and its package coincide, which is what every fixture here did until this one.
  it 'answers the package apart from the physical core on a host whose first core is not in package 0' do
    present(:proc_cpuinfo => fixture('proc_cpuinfo_second_package.txt'))

    core = System::CPU.cores.first

    expect(core.physical_id).to eq(1)
    expect(core.core_id).to eq(4)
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

  # A pass is one row under its header: a row that stops before the header's last column is a read that did not finish,
  # and answering the columns it did print would put a speed on a processor the pass never reached.
  it 'answers no speed where the pass stops short of its header' do
    present(:unix => false, :number_of_processors => '2', :processor_frequency => short_pass)

    expect(System::CPU.cores.map(&:mhz)).to all(be_nil)
  end

  # A column the pass states as something other than a number is not a speed, which is what a host whose counters answer
  # in a language this library cannot read gives. Raising over it would make the count throw where it answers nothing,
  # and the columns beside it are still readings.
  it 'answers nil for a column the pass states as no number, and the other columns beside it' do
    present(:unix => false, :number_of_processors => '2', :processor_frequency => malformed_pass)

    expect(System::CPU.cores.map(&:mhz)).to eq([2793.0, nil])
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

  # The physical count reads the same text for its topology, so a caller who asks for all three pays one read.
  it 'reads /proc/cpuinfo once for the count, the list and the physical cores' do
    System::CPU.adapter = SingleReadAdapter.new(
      :proc_cpuinfo => fixture('proc_cpuinfo_linux.txt')
    )

    expect(System::CPU.count).to eq(4)
    expect(System::CPU.cores.length).to eq(4)
    expect(System::CPU.physical).to eq(4)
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

  # The one speed a Mac states belongs to the package, and only a presented host held that: the example above hands the
  # adapter the answers it expects, so a library that attached the platform's clock to every core stayed green while
  # telling a caller a per-core figure macOS does not state. `sysctl -n hw.cpufrequency` is the clock macOS does state,
  # in Hz, once for the whole package on an Intel Mac, and on Apple silicon the key does not exist at all. Either way
  # there is no figure for a core to answer, which is what the method documents, and a figure the platform states once
  # for the package is the rating that comment refuses as a substitute for a live speed.
  describe 'the clock a Mac states' do
    # What the host's own tool states, read without a shell and under the C locale, as this suite reads a tool.
    def stated(*command)
      IO.popen({ 'LC_ALL' => 'C' }, command, :err => File::NULL, &:read).to_s.strip
    end

    it 'answers no speed for a core, on a host that states its clock once for the package' do
      skip 'this host is not a Darwin one' unless System::OS.osx?

      clock = stated('sysctl', '-n', 'hw.cpufrequency')

      expect(System::CPU.cores.map(&:mhz)).to all(be_nil)
      expect(clock.split.length).to be <= 1
    end
  end
end
