# frozen_string_literal: true

# Stands in for the adapter that reads the real host, with every answer chosen by the example. A captured
# `/proc/cpuinfo`, a captured `sysctl` answer, a Windows environment or a JRuby engine can then be presented on any
# runner, and `asked` records which answers the product code reached for.
#
# It extends the real adapter so the answers it does not present keep the reading the library would take, and the work
# the adapter does over them, such as folding a machine name through the table and keeping the answer, is the same
# work the real host gets.
class CpuFixtureAdapter < System::CPU::Adapter
  # Every answer the product code may ask for, all unknown until the example sets one.
  ANSWERS = {
    :nprocessors => nil,
    :java_processors => nil,
    :proc_cpuinfo => nil,
    :present_cpus => nil,
    :sysctl => nil,
    :number_of_processors => nil,
    :processor_frequency => nil,
    :cpu_topology => nil,
    :physical_sysctl => nil,
    :windows_physical => nil,
    :apple_silicon => nil,
    :proc_translated => nil,
    :host_cpu => nil,
    :mac => nil,
    :windows => nil,
    :machine => nil,
    :windows_architecture => nil,
    :linux => nil,
    :process_cgroups => nil,
    :cgroup_v2_root => nil,
    :cgroup_v1_root => nil
  }.freeze

  def initialize(answers = {})
    super()
    @answers = ANSWERS.merge(answers)
    @unix = answers.fetch(:unix, true)
    @asked = []
  end

  # The sources `System::CPU.count` consulted, in the order it consulted them.
  #
  # @return [Array<Symbol>]
  attr_reader :asked

  def unix?
    @unix
  end

  def nprocessors
    ask(:nprocessors)
  end

  def java_processors
    ask(:java_processors)
  end

  def proc_cpuinfo
    ask(:proc_cpuinfo)
  end

  def present_cpus
    ask(:present_cpus)
  end

  def sysctl
    ask(:sysctl)
  end

  def number_of_processors
    ask(:number_of_processors)
  end

  def processor_frequency
    ask(:processor_frequency)
  end

  # The topology is stated per CPU, so an answer may be a callable taking the CPU's index rather than one pair for
  # every CPU.
  def cpu_topology(index)
    @asked << :cpu_topology
    answer = @answers.fetch(:cpu_topology)
    answer.respond_to?(:call) ? answer.call(index) : answer
  end

  def physical_sysctl
    ask(:physical_sysctl)
  end

  def windows_physical
    ask(:windows_physical)
  end

  def apple_silicon
    ask(:apple_silicon)
  end

  # The facts whether this process is translated consults: the platform, the one sysctl a Mac states it with, and the
  # architecture this Ruby was built for.
  %i[mac? windows? proc_translated host_cpu].each do |source|
    define_method(source) { ask(source.to_s.delete('?').to_sym) }
  end

  def machine
    ask(:machine)
  end

  def windows_architecture
    ask(:windows_architecture)
  end

  def linux?
    ask(:linux)
  end

  def process_cgroups
    ask(:process_cgroups)
  end

  def cgroup_v2_root
    ask(:cgroup_v2_root)
  end

  def cgroup_v1_root
    ask(:cgroup_v1_root)
  end

  private

  def ask(source)
    @asked << source
    @answers.fetch(source)
  end
end

# An adapter for one question: whether the product code reads a source more often than it needs to. `/proc/cpuinfo` is
# generated per read rather than served from the page cache, so a list that reads it beside the count already read it
# pays for the file twice. This one raises on the second ask, which turns that into a failure rather than a figure
# nobody compares.
class SingleReadAdapter < CpuFixtureAdapter
  def proc_cpuinfo
    @reads = (@reads || 0) + 1
    raise 'proc_cpuinfo was read twice' if @reads > 1

    super
  end
end

# The same question for Windows, where the list and every speed in it come from one `typeperf` pass. A second pass is a
# child process run for a figure already in hand, so this adapter raises on it.
class SingleCounterAdapter < CpuFixtureAdapter
  def processor_frequency
    @passes = (@passes || 0) + 1
    raise 'the counter set was read twice' if @passes > 1

    super
  end
end
