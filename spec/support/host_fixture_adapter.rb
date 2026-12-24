# frozen_string_literal: true

# Stands in for the adapters that read the real host on behalf of {System::Memory}, {System::Uptime},
# {System::LoadAverage} and {System::Filesystem}, with every answer chosen by the example. A captured `/proc/meminfo`,
# a macOS `sysctl` answer or the Windows tools can then be presented on any runner, and `asked` records which answers
# the product code reached for.
class HostFixtureAdapter
  # Every answer the product code may ask for, all unknown until the example sets one.
  ANSWERS = {
    :proc_meminfo => nil,
    :sysctl_memsize => nil,
    :sysctl_physmem => nil,
    :sysctl_physmem64 => nil,
    :vm_stat => nil,
    :windows_memory => nil,
    :cgroup_limit => nil,
    :cgroup_usage => nil,
    :proc_uptime => nil,
    :sysctl_boottime => nil,
    :windows_boot_time => nil,
    :proc_loadavg => nil,
    :sysctl_loadavg => nil,
    :df => nil,
    :volumes => nil
  }.freeze

  def initialize(answers = {})
    @answers = ANSWERS.merge(answers)
    @unix = answers.fetch(:unix, true)
    @asked = []
    @calls = []
  end

  # The sources the product code consulted, in the order it consulted them.
  #
  # @return [Array<Symbol>]
  attr_reader :asked

  # Each source consulted with the arguments it was given, in the order it was consulted, for the one source that
  # takes an argument: `df` asks about one path when a caller asks about one path.
  #
  # @return [Array<Array>] a pair of the source and its arguments.
  attr_reader :calls

  # Change what a source answers, which is how an example presents a host whose free space moved between two calls.
  def []=(source, answer)
    @answers[source] = answer
  end

  def unix?
    @unix
  end

  # One method per answer, each recording that it was asked, and with what, before answering.
  ANSWERS.each_key do |source|
    define_method(source) { |*arguments| ask(source, arguments) }
  end

  private

  def ask(source, arguments)
    @asked << source
    @calls << [source, arguments]
    @answers.fetch(source)
  end
end
