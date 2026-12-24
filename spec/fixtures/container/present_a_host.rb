# frozen_string_literal: true

# The host the container check is shown, chosen by the example that runs it.
#
# The check's only input is the container it runs in: `/proc/meminfo` states the machine's memory there while the
# process is killed at the container's limit, and the CPUs it may run on are a subset of the ones installed. A child is
# given a whole host here instead, through the adapters the library keeps for presenting another one, so a fault can be
# shown to the check on any runner and without a container.
#
# The example names the host in `PRESENTED_HOST`. Every host here is a machine with 4 GiB and 8 processors, which is
# what `/proc/meminfo` and `/proc/cpuinfo` state, and the container's own two facts are what the entries differ in: the
# limit the process is held to, the pages it already holds, how many CPUs it may run on, and the CPU quota its cgroup
# states.
require 'system'
require 'fileutils'
require 'tmpdir'
require_relative '../../support/cpu_fixture_adapter'
require_relative '../../support/host_fixture_adapter'

MIB = 1024 * 1024

# What a 4 GiB machine states for itself at rest, with 2 GiB of it available.
MACHINE = "MemTotal:        4194304 kB\nMemAvailable:    2097152 kB\n"

# What a kernel before 3.14 states: `MemAvailable` arrived with Linux 3.14, so a kernel without it says nothing about
# what a process can still be given. 200 MiB, which is under the check's limit, so the total is not what refuses it.
BEFORE_MEMAVAILABLE = "MemTotal:         204800 kB\nMemFree:          102400 kB\n"

# The line the kernel writes for each of the 8 processors the machine has.
CPUINFO = Array.new(8) { |index| "processor\t: #{index}\n" }.join

# What a version 2 cgroup states when the container was given no `--cpus`, which is the runner's own case: the cpuset
# is the only limit it was started with.
NO_QUOTA = "max 100000\n"

# What a container started with `--cpus=1.5` states: a quota of one and a half seconds of CPU time per second.
QUOTA = "150000 100000\n"

HOSTS = {
  # A container capped at 256 MiB and given two CPUs: the cgroup states both, and the process already holds 100 MiB of
  # its limit, so what it can still be given is under the cap as well.
  'capped' => { :meminfo => MACHINE, :limit => 256 * MIB, :usage => 100 * MIB, :nprocessors => 2 },
  # The same container with no cgroup limit the process can see, so the machine's 4 GiB is the answer it is given.
  'host_memory' => { :meminfo => MACHINE, :limit => nil, :usage => nil, :nprocessors => 2 },
  # The same container with nothing answering how many CPUs the process may run on, so `usable` falls back to the count.
  'installed_cpus' => { :meminfo => MACHINE, :limit => 256 * MIB, :usage => 100 * MIB, :nprocessors => nil },
  # A kernel before 3.14 inside a container that states no limit: nothing on this host can say what is available.
  'no_available' => { :meminfo => BEFORE_MEMAVAILABLE, :limit => nil, :usage => nil, :nprocessors => 2 },
  # A machine whose processor list holds one line while the process may run on two CPUs, which is a host that hides most
  # of itself rather than a machine with one processor. The check refuses the pair rather than printing a figure for a
  # count it cannot trust, and this is the only entry that states fewer processors than the cpuset.
  'one_processor' => { :meminfo => MACHINE, :limit => 256 * MIB, :usage => 100 * MIB, :nprocessors => 2,
                       :cpuinfo => "processor\t: 0\n" },
  # The same two-CPU container started with `--cpus=1.5` as well, which is a quota rather than a cpuset.
  'quota' => { :meminfo => MACHINE, :limit => 256 * MIB, :usage => 100 * MIB, :nprocessors => 2,
               :quota => QUOTA },
  # A host whose library reads a quota its own cgroup does not state, which is the fault the quota check exists for.
  'quota_mismatch' => { :meminfo => MACHINE, :limit => 256 * MIB, :usage => 100 * MIB, :nprocessors => 2,
                        :quota => NO_QUOTA, :library_quota => "150000 100000\n" }
}.freeze

host = HOSTS.fetch(ENV.fetch('PRESENTED_HOST'))

# The cgroup tree the check reads for itself, and the library reads through the adapter, holding what the entry states.
CGROUP_ROOT = Dir.mktmpdir('cgroups')
File.write(File.join(CGROUP_ROOT, 'cpu.max'), host.fetch(:quota, NO_QUOTA))
FileUtils.mkdir_p(File.join(CGROUP_ROOT, 'library'))
File.write(File.join(CGROUP_ROOT, 'library', 'cpu.max'), host[:library_quota]) if host[:library_quota]
at_exit { FileUtils.remove_entry(CGROUP_ROOT) if File.directory?(CGROUP_ROOT) }

System::Memory.adapter = HostFixtureAdapter.new(
  :proc_meminfo => host[:meminfo],
  :cgroup_limit => host[:limit],
  :cgroup_usage => host[:usage]
)

System::CPU.adapter = CpuFixtureAdapter.new(
  :proc_cpuinfo => host.fetch(:cpuinfo, CPUINFO),
  :nprocessors => host[:nprocessors],
  :linux => true,
  :process_cgroups => host[:library_quota] ? "0::/library\n" : "0::/\n",
  :cgroup_v2_root => CGROUP_ROOT
)
