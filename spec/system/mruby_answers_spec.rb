# frozen_string_literal: true

require 'spec_helper'
require 'open3'

# A build states the platform string itself, and nothing inside the interpreter can check it: mruby has no
# `RUBY_PLATFORM`, no `RbConfig` and no loader, so an embedded build that names the wrong host answers the wrong host
# and looks exactly like one that names the right one. The cell below holds what the build answered against what the
# runner's own tools state about the same host, one line per fact they disagree about.
#
# The two sides are handed in rather than read here, so the cell can be fed a contradiction. That is the known-fault
# test: a build answering `:darwin` on a Linux runner has to be reported, and deleting the comparison makes it pass.
RSpec.describe 'the answers an embedded build gives' do
  # What the build answered, read from the lines its program printed: `count=48`, `os=linux`, `platform=x86_64-…`.
  def answers(output)
    output.lines.filter_map do |line|
      fact, value = line.strip.split('=', 2)
      [fact, value.to_s] unless value.nil? || fact.to_s.empty?
    end.to_h
  end

  # Every fact the two sides state differently, said so that a red run names both answers.
  def disagreements(build:, runner:)
    build.filter_map do |fact, answered|
      next unless runner.key?(fact)
      next if answered.to_s == runner[fact].to_s

      "#{fact}: the build answered #{answered.inspect}, the runner says #{runner[fact].inspect}"
    end
  end

  # The runner's own answers, from tools it states for itself rather than from this library: the processors it states,
  # the name the platform gives itself, the platform string the build was asked for, its total memory, whether it holds
  # an environment at all, and the mount table the same `df -kP` prints here.
  def runner_answers
    { 'count' => runner_count.to_s,
      'os' => `uname -s`.strip.downcase,
      'platform' => runner_platform,
      'memory_total' => runner_memory.to_s,
      'env_exist' => (!ENV.empty?).to_s,
      'mounts' => runner_mounts.to_s,
      'exec_ls' => runner_exec_ls?.to_s }
  end

  # The platform string this runner asked the build for, which nothing inside the interpreter can check: the job passes
  # `--platform` to the build and the same value here, and a cell run by hand falls back to the form the build script
  # itself states, which is this host's own machine and platform. A build that writes another string, or ignores the
  # argument and writes one of its own, disagrees with this line and is reported.
  #
  # The form is the project's own and no interpreter states it whole: it is the machine, then the platform, then the C
  # library where the platform names one, and it carries no kernel version. So `RUBY_PLATFORM` is not the figure to hold
  # it against: it names no C library on Linux (`x86_64-linux`) and adds a kernel version on macOS (`arm64-darwin24`),
  # and a comparison against either would report a disagreement that is not a fault.
  def runner_platform
    ENV.fetch('MRUBY_SYSTEM_PLATFORM') { host_platform }
  end

  # The form the build script states when nothing names one: this host's machine and its platform, with the C library
  # Linux names after it.
  def host_platform
    platform = `uname -s`.strip.casecmp?('darwin') ? 'darwin' : 'linux-gnu'

    "#{`uname -m`.strip}-#{platform}"
  end

  # The processors the host states, from the list the kernel keeps one entry in on Linux and from the figure macOS
  # states for the host: the two readings the library takes on these hosts, each read from the file or the tool the
  # platform itself provides rather than from anything this library answers.
  def runner_count
    return File.read('/proc/cpuinfo').scan(/^processor\s*:/).length if File.exist?('/proc/cpuinfo')

    `sysctl -n hw.ncpu`.strip
  end

  # The total memory the host states, in bytes, which is the unit `Memory.total_bytes` answers in: the kernel's own sum
  # on Linux, and `hw.memsize` on macOS, which states bytes already and is not multiplied again.
  def runner_memory
    return File.read('/proc/meminfo')[/^MemTotal:\s+(\d+) kB$/, 1].to_i * 1024 if File.exist?('/proc/meminfo')

    `sysctl -n hw.memsize`.strip.to_i
  end

  # The rows the runner's own `df -kP` prints, counted as the library counts a table: the header states no filesystem,
  # and a blank line states nothing at all.
  def runner_mounts
    `df -kP`.lines.count { |line| !line.strip.empty? } - 1
  end

  # The facts this cell holds to a shape rather than to a runner figure, because the reading moves while it is taken:
  # an available memory and a load average read twice do not answer the same number.
  def shape_facts
    %w[memory_available load_one]
  end

  # The facts this cell holds to the runner's own answer: every fact the program prints that is not held to a shape.
  # Stated rather than taken from the runner's readings, because an example runs on every job and a host with no `/proc`
  # states none of those answers. Where a build exists, the example below holds this list and the runner's readings to
  # the same facts, so a reader dropped from either side is named by the other.
  def runner_facts
    %w[count os platform memory_total env_exist mounts exec_ls]
  end

  # The facts the program prints, read from the program rather than listed a second time by hand: a fact added to it
  # and held by nothing is the fault this cell was written against.
  def printed_facts
    build_program.scan(/puts "([a-z_]+)=/).flatten
  end

  # Whether the runner's own shell finds `ls` on the search path, which is the same question the library puts to a
  # shell on a host that cannot test a file itself. The shell is started with no shell of this one's between it and the
  # command, so the answer is the shell's own rather than a reading of this interpreter's word splitting.
  def runner_exec_ls?
    output = IO.popen(['sh', '-c', 'command -v ls'], :err => File::NULL, &:read).to_s

    !output.strip.empty?
  rescue SystemCallError
    skip 'this host has no shell to ask the search path of'
  end

  it 'reports a build whose platform contradicts the runner, naming both answers' do
    build = { 'os' => 'darwin', 'count' => '8' }

    expect(disagreements(:build => build, :runner => { 'os' => 'linux', 'count' => '8' }))
      .to eq(['os: the build answered "darwin", the runner says "linux"'])
  end

  # The count has two routes inside the library, the C library's and the kernel's, and an embedded build has only the
  # second. A build that answers a number the runner does not have is the fault that would say so.
  it 'reports a count the runner does not have, naming both numbers' do
    expect(disagreements(:build => { 'count' => '4' }, :runner => { 'count' => '8' }))
      .to eq(['count: the build answered "4", the runner says "8"'])
  end

  # The environment is the fault that read like a fact: an embedded build answered `false` while its own `ENV` held a
  # search path, so a caller was told the process had none. A build handed that answer has to be reported.
  it 'reports a build that states no environment where the runner holds one' do
    expect(disagreements(:build => { 'env_exist' => 'false' }, :runner => { 'env_exist' => 'true' }))
      .to eq(['env_exist: the build answered "false", the runner says "true"'])
  end

  it 'reports nothing when the build agrees with every fact the runner states' do
    expect(disagreements(:build => { 'os' => 'linux', 'count' => '8' }, :runner => { 'os' => 'linux', 'count' => '8' }))
      .to eq([])
  end

  # The search path is the last reader an embedded build could not answer: its interpreter has no `File.executable?`,
  # so `executable_exists?` said nothing at all there while the shell it starts every child through was there to make
  # the search. A build handing back nothing for a command the runner's own shell finds has to be reported.
  it 'reports a build that states nothing about a command the runner finds' do
    expect(disagreements(:build => { 'exec_ls' => '' }, :runner => { 'exec_ls' => 'true' }))
      .to eq(['exec_ls: the build answered "", the runner says "true"'])
  end

  # The program the build is asked to run, one `fact=answer` line per fact this cell holds. Written for mruby rather
  # than for this interpreter, so the facts are joined rather than interpolated here: an interpolation in this string
  # would be answered by the suite's Ruby before mruby ever saw it.
  def build_program
    'puts "count=" + System::CPU.count.to_s; puts "os=" + System::OS.name.to_s; ' \
      'puts "platform=" + System::Ruby.platform.to_s; ' \
      'puts "memory_total=" + System::Memory.total_bytes.to_s; ' \
      'puts "memory_available=" + System::Memory.available_bytes.to_s; ' \
      'puts "load_one=" + System::LoadAverage.one_minute.to_s; ' \
      'puts "env_exist=" + System::Environment.exist?.to_s; ' \
      'puts "mounts=" + (System::Filesystem.mounts || []).length.to_s; ' \
      "puts \"exec_ls=\" + System::Environment.executable_exists?('ls').to_s"
  end

  # Every fact the program prints is held by this cell, to the runner's own answer or to a shape: a reading the build
  # prints and the comparison drops is a fact nobody checked, which is what the platform string was while the job
  # beside this file said the runner's `uname` decided it. This runs on every job, so it reads the list of facts rather
  # than the runner's answers, which only a host with a `/proc` states.
  it 'holds every fact the build prints to the runner or to a shape, so none is read and dropped' do
    expect(printed_facts - shape_facts - runner_facts).to eq([])
  end

  # The build itself, on the one class that builds it. Everything above works without an interpreter; this is the part
  # that only the job can prove, so it is skipped rather than passed when no build was named.
  it 'agrees with the runner it was built on, fact by fact' do
    binary = ENV.fetch('MRUBY_SYSTEM_MRUBY', nil)
    skip 'no embedded build was named, so there is nothing to compare with the runner' if binary.nil?

    output, status = Open3.capture2e(binary, '-e', build_program)

    expect(status.exitstatus).to eq(0), output
    build = answers(output)

    # Every fact the program prints has to arrive: the comparison walks the build's keys, so a build that stopped
    # printing one would be read as agreeing about it on every host.
    expect(build.keys).to match_array(printed_facts)

    # The available memory and the load average move while the two are read, so they are held to the shape a reading
    # has rather than to a figure: a reader that answered nothing is the fault these lines would catch. Available memory
    # is a figure a host states through a child, `/proc/meminfo` on Linux and the counters `vm_stat` prints on macOS,
    # and an embedded build reaches both through its one child route: so the shape is a positive count on a host that
    # states one and the empty value on a host that states none, and a build answering the other one is caught either
    # way. The host is asked rather than this library, since a reading held to the code that reads it holds nothing.
    if File.exist?('/proc/meminfo') || File.executable?('/usr/bin/vm_stat')
      expect(build['memory_available'].to_i).to be_positive
    else
      expect(build['memory_available']).to eq('')
    end
    expect(build['load_one'].to_f).not_to be_negative

    # An embedded build carries no `File.executable?`, so the search is the shell's own, one child run, and the answer
    # is the one the runner's shell gives for the same name. A reader that went back to answering nothing is reported
    # by the comparison below, and the cell is fed that answer above.
    expect(build['exec_ls']).to eq(runner_exec_ls?.to_s)

    # The facts this cell holds to the runner and the facts it reads the runner for are the same list: a reader
    # dropped from one side leaves a fact compared on the other alone, which is the fault that started this.
    expect(runner_answers.keys).to match_array(runner_facts)

    # The cell that guards this build is shown to be live before it is believed: handed a platform the runner does not
    # have, it has to report one disagreement. Without this the example would pass on a build it never looked at. The
    # comparison comes first, so a build that disagrees with the runner is reported as the disagreement it is rather
    # than as a self-check that counted one too many.
    expect(disagreements(:build => build, :runner => runner_answers)).to eq([])
    expect(disagreements(:build => build.merge('os' => 'nowhere'), :runner => runner_answers).length).to eq(1)

    # The platform string is the fact this job exists for, so it is held to the same treatment here rather than only in
    # the run that demonstrated it: handed a string the runner is not, the comparison names both answers.
    expect(disagreements(:build => { 'platform' => 'nowhere' }, :runner => runner_answers))
      .to eq(["platform: the build answered \"nowhere\", the runner says \"#{runner_platform}\""])
  end
end
