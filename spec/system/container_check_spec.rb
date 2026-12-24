# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'pathname'
require 'rbconfig'

# The container check holds the readings a process is given inside a capped container against the limits the container
# was started with: `/proc/meminfo` still states the machine's memory there, and the CPUs the process may run on are a
# subset of the ones installed. It ran once per run and had no example, because its only input is the container it runs
# in and a fault needs one. The library's adapters are the route: a child started with `-r` a presentation file, before
# the script's own `require 'system'`, is given a host of the example's choosing, on every runner and without Docker.
RSpec.describe 'the container check', :slow do
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check, run as CI runs it, in a child whose readings are the presentation's rather than this host's. Its output
  # is put through the replacement the library makes to a name it answers, because a Windows child writes in the job's
  # codepage and a String holding those bytes raises when it is compared.
  def check(presenting)
    output, status = Open3.capture2e(
      { 'PRESENTED_HOST' => presenting },
      RbConfig.ruby,
      '-I', repository.join('lib').to_s,
      '-r', repository.join('spec', 'fixtures', 'container', 'present_a_host.rb').to_s,
      repository.join('script', 'container_check.rb').to_s
    )

    [output.dup.force_encoding(Encoding::UTF_8).scrub, status]
  end

  # JRuby on Windows keeps none of what a child writes, so a host that cannot read one states that gap rather than
  # asserting a read that cannot happen.
  before { skip 'this host cannot read what a child writes' unless ChildOutput.reads? }

  # The command line, read before anything is read from the host. Every other check in `script/` states a banner and
  # refuses a word it cannot read; this one read no command line at all, so `--help` ran the check and answered with the
  # container's memory limit, which names a fault of the host to a caller who asked for usage.
  def command_line(*args)
    output, status = Open3.capture2e(
      RbConfig.ruby,
      '-I', repository.join('lib').to_s,
      repository.join('script', 'container_check.rb').to_s,
      *args
    )

    [output.dup.force_encoding(Encoding::UTF_8).scrub, status]
  end

  it 'prints the usage it states and exits zero when asked for help, rather than reading the host' do
    output, status = command_line('--help')

    expect(output).to include('usage: ruby -Ilib script/container_check.rb')
    expect(output).not_to include('byte limit')
    expect(status.exitstatus).to eq(0)
  end

  # A command line it cannot read is not a container that answers wrong, and two exit codes are what tell them apart:
  # before this, both faults arrived as exit 1 and a reader could not say which one the log was about.
  it 'refuses an argument it does not read before it reads the host, and exits two rather than one' do
    output, status = command_line('--bogus')

    expect(output).to include('container_check: invalid option: --bogus')
    expect(output).not_to include('byte limit')
    expect(status.exitstatus).to eq(2)
  end

  # The reading the check exists for: a process capped at 256 MiB that reads `/proc/meminfo` is told the machine's 4 GiB
  # and is killed long before then.
  it 'refuses a host whose total is the machine\'s, naming the figure and the limit it exceeds' do
    output, status = check('host_memory')

    expect(status).not_to be_success
    expect(output).to include('total 4294967296 is above the 268435456 byte limit')
  end

  # The other half: `--cpuset-cpus=0-1` leaves the installed count at the machine's, and a usable count that answers it
  # would size a thread pool for CPUs the process cannot run on. This is the mutant the mutant run records as reachable
  # only here.
  it 'refuses a host where usable answers the installed count, naming both counts' do
    output, status = check('installed_cpus')

    expect(status).not_to be_success
    expect(output).to include('usable 8 is not the 2 CPU cpuset')
  end

  # A kernel before 3.14 states no `MemAvailable`, and a container that states no limit leaves it unanswered: the check
  # refuses rather than passing a reading it does not have, and says which reading it is missing.
  it 'refuses a host that states no available memory, rather than calling nil a figure above the limit' do
    output, status = check('no_available')

    expect(status).not_to be_success
    expect(output).to include('available nil states no figure')
  end

  # A host that hides most of itself: `/proc/cpuinfo` names one processor while the process may run on two. The count
  # and the cpuset cannot both be right, so the check refuses the pair rather than printing a figure sized for a host it
  # could not read.
  it 'refuses a host whose installed count is below the cpuset' do
    output, status = check('one_processor')

    expect(status).not_to be_success
    expect(output).to include('installed 1 is fewer than the cpuset')
  end

  # A check is worth what its passing case is worth: these are the figures a container capped at 256 MiB and given two
  # CPUs answers, and the refusals above are the faults' only if this one passes. A job started with
  # `--cpuset-cpus=0-1` and no `--cpus` states no quota, because the cpuset is the only limit it was given.
  it 'passes on a host that answers the limit and the cpuset, and prints the figures it read' do
    output, status = check('capped')

    expect(status).to be_success, output
    expect(output).to include('total 268435456, available 163577856, limit 268435456, cpus installed 8, usable 2, ' \
                              'quota nil, available cpus 2')
  end

  # The same job with a `--cpus=1.5` added: the container states a quota rather than a set, and the worker count is the
  # quota rounded up rather than the cpuset or the installed count.
  it 'passes on a container started with a quota, and prints the quota it read' do
    output, status = check('quota')

    expect(status).to be_success, output
    expect(output).to include('quota 1.5, available cpus 2')
  end

  # The reading the quota check exists for: a library that answers a quota the container's own cgroup does not state
  # would size a pool from a limit nobody set, so the check names both figures rather than printing one.
  it 'refuses a host whose quota differs from the one the cgroup states, naming both figures' do
    output, status = check('quota_mismatch')

    expect(status).not_to be_success
    expect(output).to include('quota 1.5 differs from the nil the cgroup states')
  end
end
