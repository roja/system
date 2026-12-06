# frozen_string_literal: true

# Stands in for the adapter that reads the real host, with every answer chosen by the example. A captured
# `/proc/cpuinfo`, a captured `sysctl` answer, a Windows environment or a JRuby engine can then be presented on any
# runner, and `asked` records which answers the product code reached for.
class CpuFixtureAdapter
  # Every answer the product code may ask for, all unknown until the example sets one.
  ANSWERS = {
    :nprocessors => nil,
    :java_processors => nil,
    :proc_cpuinfo => nil,
    :present_cpus => nil,
    :sysctl => nil,
    :number_of_processors => nil
  }.freeze

  def initialize(answers = {})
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

  private

  def ask(source)
    @asked << source
    @answers.fetch(source)
  end
end
