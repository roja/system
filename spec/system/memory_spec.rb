# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'

# The recorded answers live in spec/fixtures/memory: `proc_meminfo_linux.txt` is the `/proc/meminfo` of a 48 GiB Linux
# host, `sysctl_hw_memsize.txt` holds what `sysctl -n hw.memsize` prints on a 16 GiB macOS host, and
# `windows_operating_system.txt` the two properties the Windows operating system class reports, in kilobytes.
RSpec.describe System::Memory do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'memory', name).read
  end

  describe '.total_bytes' do
    # Callers divide by the total (a ratio of what is used, a percentage), so it has to be a positive Integer of bytes
    # rather than a zero or a string on any host the suite runs on.
    it 'reports the installed memory as a positive Integer of bytes' do
      skip 'this host cannot read what a child writes' unless ChildOutput.reads?
      expect(described_class.total_bytes).to be_a(Integer).and be > 0
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # /proc/meminfo states kilobytes, and a caller reads bytes, so the multiply is the part that has to be pinned.
      it 'reads MemTotal from /proc/meminfo and answers bytes' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'),
                :sysctl_memsize => fixture('sysctl_hw_memsize.txt'))

        expect(described_class.total_bytes).to eq(50_331_648 * 1024)
      end

      it 'reads hw.memsize on a macOS host, which has no /proc/meminfo' do
        present(:sysctl_memsize => fixture('sysctl_hw_memsize.txt'))

        expect(described_class.total_bytes).to eq(17_179_869_184)
      end

      # FreeBSD states its memory in hw.physmem and OpenBSD and NetBSD in hw.physmem64, and none of the three has
      # hw.memsize, so a host that answers only the macOS name has no total at all.
      it 'reads hw.physmem on a BSD host, which has no hw.memsize' do
        present(:sysctl_physmem => fixture('sysctl_hw_physmem.txt'))

        expect(described_class.total_bytes).to eq(17_179_869_184)
      end

      # A host that has no such name answers nothing at all rather than failing, and an empty answer is still an
      # answer: reading it as a figure left the three names short-circuiting before the one that does answer.
      it 'reads the name that answers where an earlier name answers nothing' do
        present(:sysctl_memsize => '', :sysctl_physmem => fixture('sysctl_hw_physmem.txt'))

        expect(described_class.total_bytes).to eq(17_179_869_184)
      end

      it 'reads hw.physmem64 where the host states its memory in that name' do
        present(:sysctl_physmem64 => fixture('sysctl_hw_physmem.txt'))

        expect(described_class.total_bytes).to eq(17_179_869_184)
      end

      # Windows has no sysctl, so its own memory class answers, and nothing starts a `sysctl` there.
      it 'reads the Windows memory properties, without asking for sysctl' do
        adapter = present(:unix => false, :windows_memory => fixture('windows_operating_system.txt'))

        expect(described_class.total_bytes).to eq(16_777_216 * 1024)
        expect(adapter.asked).not_to include(:sysctl_memsize)
      end

      # The installed memory is fixed at boot, and on Windows stating it meant starting PowerShell for every call.
      it 'reads the installed total once, however many times it is asked' do
        adapter = present(:unix => false, :windows_memory => fixture('windows_operating_system.txt'))

        3.times { described_class.total_bytes }

        expect(adapter.asked.count(:windows_memory)).to eq(1)
      end

      # What is left moves with every allocation, so it is never kept: a kept figure is a forecast, not a reading.
      it 'reads what is available on every call, whatever it read the time before' do
        adapter = present(:proc_meminfo => fixture('proc_meminfo_linux.txt'))

        described_class.available_bytes
        asked_once = adapter.asked.count(:proc_meminfo)
        described_class.available_bytes

        expect(adapter.asked.count(:proc_meminfo)).to be > asked_once
      end

      # A container capped at 256 MiB still reads the host's 40 GiB from /proc/meminfo, and a process there is
      # killed at the cap, so both figures answer the smaller of the host's and the container's.
      it 'answers the container limit rather than the host total' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'),
                :cgroup_limit => 268_435_456, :cgroup_usage => 134_217_728)

        expect(described_class.total_bytes).to eq(268_435_456)
        expect(described_class.available_bytes).to eq(268_435_456 - 134_217_728)
      end

      # A container is killed at its cap, and the pages it holds count against it, so the usage can pass the limit
      # between the read and the kill: 300 MiB held against a 256 MiB cap is a subtraction below zero, and a caller
      # dividing by a negative allowance budgets nothing at best. The floor answers that nothing is left rather than a
      # figure under it.
      it 'answers nothing available where the cgroup holds more than its limit' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'),
                :cgroup_limit => 268_435_456, :cgroup_usage => 300 * 1024 * 1024)

        expect(described_class.total_bytes).to eq(268_435_456)
        expect(described_class.available_bytes).to eq(0)
      end

      # A cgroup that holds the whole machine imposes nothing: a limit equal to the host's total is not a container
      # cap, and the host's own finer figures stand rather than a coarser subtraction from the same number.
      it 'ignores a limit that is not below the host total' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'),
                :cgroup_limit => 50_331_648 * 1024, :cgroup_usage => 40 * 1024 * 1024 * 1024)

        expect(described_class.total_bytes).to eq(50_331_648 * 1024)
        expect(described_class.available_bytes).to eq(49_937_052 * 1024)
      end

      # A host without a cgroup, or a container with no limit set, is a host whose own figures stand.
      it 'answers the host figures when no cgroup sets a limit' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'), :cgroup_usage => 134_217_728)

        expect(described_class.total_bytes).to eq(50_331_648 * 1024)
      end

      # Version 2 states the word "max" where no limit is set, and version 1 a number no host reaches: neither is a
      # two-exabyte container.
      it 'ignores both ways a cgroup states that no limit is set' do
        adapter = System::Memory::Adapter.new
        stat = ->(value) { adapter.send(:stated_limit, value) }

        expect([stat.call("max\n"), stat.call((1 << 60).to_s), stat.call("268435456\n")])
          .to eq([nil, nil, 268_435_456])
      end

      # A systemd unit, or a container running in the host's own cgroup namespace, states its limit on a directory
      # below the root of the hierarchy. Reading only the root missed it, and the process was held to a limit the
      # library could not see, so the chain from the process's own cgroup up to the root is walked.
      it 'takes the smallest limit in the chain above the cgroup this process is in' do
        Dir.mktmpdir('cgroups') do |root|
          FileUtils.mkdir_p(File.join(root, 'system.slice'))
          File.write(File.join(root, 'memory.max'), "max\n")
          File.write(File.join(root, 'system.slice', 'memory.max'), "268435456\n")

          adapter = described_class::Adapter.new

          expect(adapter.send(:limit_in, root, 'memory.max', '/system.slice/rubyd.service')).to eq(268_435_456)
        end
      end

      # Two limits in the chain, the smaller one at the root: the limit that holds is the smallest, not the first read.
      it 'takes the smallest limit in the chain, not the first one it reads' do
        Dir.mktmpdir('cgroups') do |root|
          FileUtils.mkdir_p(File.join(root, 'system.slice'))
          File.write(File.join(root, 'memory.max'), "268435456\n")
          File.write(File.join(root, 'system.slice', 'memory.max'), "536870912\n")

          adapter = described_class::Adapter.new

          expect(adapter.send(:limit_in, root, 'memory.max', '/system.slice/rubyd.service')).to eq(268_435_456)
        end
      end

      # The path the limit is read at is the one `/proc/self/cgroup` names, and reading the root alone is what missed a
      # systemd unit's `MemoryMax=` in the first place, so the whole call is exercised rather than its two halves.
      it 'reads the limit at the path this process is in, not only at the root' do
        Dir.mktmpdir('cgroups') do |root|
          FileUtils.mkdir_p(File.join(root, 'user.slice'))
          File.write(File.join(root, 'memory.max'), "max\n")
          File.write(File.join(root, 'user.slice', 'memory.max'), "134217728\n")

          adapter = described_class::Adapter.new
          stub_const('System::Memory::Adapter::CGROUP_V2', root)
          stub_const('System::Memory::Adapter::CGROUP_V1', File.join(root, 'v1'))
          allow(adapter).to receive(:process_cgroups).and_return("0::/user.slice/session.scope\n")

          expect(adapter.cgroup_limit).to eq(134_217_728)
        end
      end

      # A host that keeps the older hierarchy states its limit under the memory controller's own directory, and keeps
      # no `memory.max` above it, so the second route in `cgroup_limit` is the one that answers. The limit sits at the
      # path `/proc/self/cgroup` names for that hierarchy rather than at its root, which is what makes this example say
      # that route is read at all.
      it 'reads the limit from the version 1 hierarchy where the host keeps no version 2 one' do
        Dir.mktmpdir('cgroups') do |root|
          FileUtils.mkdir_p(File.join(root, 'v2'))
          FileUtils.mkdir_p(File.join(root, 'v1', 'docker', 'abc'))
          File.write(File.join(root, 'v1', 'docker', 'abc', 'memory.limit_in_bytes'), "134217728\n")

          adapter = described_class::Adapter.new
          stub_const('System::Memory::Adapter::CGROUP_V2', File.join(root, 'v2'))
          stub_const('System::Memory::Adapter::CGROUP_V1', File.join(root, 'v1'))
          allow(adapter).to receive(:process_cgroups).and_return("12:memory:/docker/abc\n11:cpu,cpuacct:/docker/abc\n")

          expect(adapter.cgroup_limit).to eq(134_217_728)
        end
      end

      # The figures the limit is read from are the ones on the cgroup that holds this process, closest first.
      it 'reads what this process holds from its own cgroup rather than from the root' do
        Dir.mktmpdir('cgroups') do |root|
          FileUtils.mkdir_p(File.join(root, 'system.slice'))
          File.write(File.join(root, 'memory.current'), "999\n")
          File.write(File.join(root, 'system.slice', 'memory.current'), "134217728\n")

          adapter = described_class::Adapter.new

          expect(adapter.send(:usage_in, root, 'memory.current', '/system.slice')).to eq(134_217_728)
        end
      end

      # Which cgroup a process is in is stated once per hierarchy: version 2 on the line with no controller, and
      # version 1 on the line naming the memory controller.
      it 'reads which cgroup this process is in, in both hierarchy versions' do
        adapter = described_class::Adapter.new
        version_two = "0::/system.slice/rubyd.service\n"
        version_one = "12:memory:/docker/abc\n11:cpu,cpuacct:/docker/abc\n"

        expect(adapter.send(:self_path, :v2, version_two)).to eq('/system.slice/rubyd.service')
        expect(adapter.send(:self_path, :v1, version_one)).to eq('/docker/abc')
        expect(adapter.send(:self_path, :v2, version_one)).to eq('')
      end

      # Real PowerShell output ends its lines with CRLF.
      it 'reads Windows memory output that ends its lines with CRLF' do
        present(:unix => false, :windows_memory => fixture('windows_operating_system_crlf.txt'))

        expect([described_class.total_bytes, described_class.available_bytes])
          .to eq([16_777_216 * 1024, 8_388_608 * 1024])
      end

      # A tool that answered with an error message has not answered with a figure, and a figure is never made from it.
      it 'reads nothing out of error text' do
        present(:unix => false, :windows_memory => 'Get-CimInstance : Access is denied.')

        expect { described_class.total_bytes }.to raise_error(System::Memory::UnknownTotal)
      end

      # A unix host has no Windows class to ask, so no child process is started there for one, and its total is
      # unknown rather than another platform's.
      it 'does not ask the Windows class on a unix host' do
        present(:unix => true, :windows_memory => fixture('windows_operating_system.txt'))

        expect { described_class.total_bytes }.to raise_error(System::Memory::UnknownTotal)
      end

      it 'asks no child process for the Windows class on a unix host' do
        adapter = present(:proc_meminfo => fixture('proc_meminfo_linux.txt'),
                          :windows_memory => fixture('windows_operating_system.txt'))
        described_class.total_bytes

        expect(adapter.asked).not_to include(:windows_memory)
      end

      # A total no path can answer raises and names what was tried, rather than answering zero.
      it 'raises UnknownTotal naming every path it tried when nothing answers' do
        present
        paths = ['/proc/meminfo', 'sysctl -n hw.memsize', 'Win32_OperatingSystem']

        expect { described_class.total_bytes }.to raise_error(System::Memory::UnknownTotal) do |error|
          expect(paths.reject { |path| error.message.include?(path) }).to be_empty
        end
      end
    end
  end

  describe '.available_bytes' do
    # A number a caller formats or compares, so it answers a plausible figure wherever the host states one, and nil
    # on the host whose memory source carries only the installed total.
    it 'reports the memory still available as a positive Integer of bytes' do
      skip 'this host cannot read what a child writes' unless ChildOutput.reads?
      if System::OS.linux? || System::OS.windows? || System::OS.osx?
        expect(described_class.available_bytes).to be_a(Integer).and be > 0
      else
        expect(described_class.available_bytes).to be_nil
      end
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      it 'reads MemAvailable from /proc/meminfo, not MemFree, and answers bytes' do
        present(:proc_meminfo => fixture('proc_meminfo_linux.txt'))

        expect(described_class.available_bytes).to eq(49_937_052 * 1024)
      end

      # MemAvailable arrived in Linux 3.14 and MemFree is a different, much smaller figure: answering it here would be
      # the guessed number ladder 2c rules out.
      it 'answers nil on a kernel that predates MemAvailable' do
        present(:proc_meminfo => "MemTotal:       50331648 kB\nMemFree:        49647324 kB\n")

        expect(described_class.available_bytes).to be_nil
      end

      # macOS answers what is available only through its page statistics, and the four counters a process can still be
      # given are the free pages, the two classes the kernel reclaims, and the pages it may discard. Wired, active and
      # compressed pages sit in the same table and are not available, so a sum over every line answers many times this
      # figure: the active count alone here is five times the four together.
      it 'reads the four counters macOS states as available, in the page size its header states' do
        present(:sysctl_memsize => fixture('sysctl_hw_memsize.txt'), :vm_stat => fixture('vm_stat_macos.txt'))

        expect(described_class.available_bytes).to eq(151_109 * 16_384)
      end

      # The pages are counted in whatever size the header names, which is 16 KiB on Apple silicon and 4 KiB on an
      # Intel Mac: a page size assumed rather than read is a factor of four out, in either direction.
      it 'answers the page size the header states, not one this library assumes' do
        counters = fixture('vm_stat_macos.txt')
        present(:sysctl_memsize => fixture('sysctl_hw_memsize.txt'),
                :vm_stat => Plant.plant(counters, 'page size of 16384 bytes', 'page size of 4096 bytes'))

        expect(described_class.available_bytes).to eq(151_109 * 4_096)
      end

      # A host whose page statistics cannot be read states nothing, and a figure it did not state is not a figure: the
      # installed total is in the same adapter and must not be offered in its place.
      it 'answers nil where the page statistics cannot be read' do
        present(:sysctl_memsize => fixture('sysctl_hw_memsize.txt'))

        expect(described_class.available_bytes).to be_nil
      end

      it 'reads the free memory Windows reports and answers bytes' do
        present(:unix => false, :windows_memory => fixture('windows_operating_system.txt'))

        expect(described_class.available_bytes).to eq(8_388_608 * 1024)
      end

      # The installed figure is fixed at boot, so asking what is available must not ask the host for it again: on macOS
      # that was three `sysctl` processes on every call, spent to answer nil.
      it 'reads the installed total once, however often the available figure is asked for' do
        present(:sysctl_memsize => fixture('sysctl_hw_memsize.txt'))

        described_class.total_bytes
        described_class.available_bytes
        described_class.available_bytes

        expect(described_class.adapter.asked.count(:sysctl_memsize)).to eq(1)
      end
    end
  end
end
