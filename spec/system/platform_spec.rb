# frozen_string_literal: true

require 'spec_helper'
require 'time'
require 'tmpdir'

# The fixture examples pin what each path parses, on every runner. This one asks the platform's own tool for the same
# answers, so a parser that drifts from the platform it describes is caught on that platform itself.
RSpec.describe 'the platform the suite runs on' do
  # The processors installed, which is the number /proc/cpuinfo reports. `nproc` without `--all` answers the affinity
  # mask the process was started with instead.
  def linux_count
    tool('nproc', '--all')
  end

  # The kernel's own count on the BSDs and on macOS.
  def unix_count
    tool('sysctl', '-n', 'hw.ncpu')
  end

  # The WMI answer Windows keeps for the number of logical processors, summed over sockets.
  def windows_count
    query = '(Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum'

    tool('powershell', '-NoProfile', '-NonInteractive', '-Command', query)
  end

  def platform_count
    if System::OS.linux?
      linux_count
    elsif System::OS.unix?
      unix_count
    else
      windows_count
    end
  end

  # The processors this process may use, which every UNIX states with the affinity-aware tool and Windows states as
  # the logical processors of the group the process runs in.
  def platform_usable_count
    if System::OS.linux?
      tool('nproc')
    elsif System::OS.unix?
      unix_count
    else
      windows_count
    end
  end

  def platform_name
    case uname
    when 'Linux' then [:linux]
    when 'Darwin' then %i[osx darwin]
    when /\A(Free|Open|Net)BSD\z/ then [:bsd]
    when 'SunOS' then [:solaris]
    else [ENV['OS'] == 'Windows_NT' ? :windows : :unknown]
    end
  end

  # The one tool every UNIX has, and the reason a Windows host has no answer here.
  def uname
    tool('uname', '-s')
  rescue SystemCallError
    nil
  end

  # Run a tool without a shell, and read only what it prints. Every tool this example compares numbers with runs under
  # `LC_ALL=C`, as the library's own children do: macOS localises what `uptime` and `sysctl` print, and an oracle that
  # read `2,82` as two numbers would disagree with a library that had read it correctly.
  def tool(*command)
    IO.popen({ 'LC_ALL' => 'C' }, command, :err => File::NULL, &:read).to_s.strip
  end

  # The same run, for a tool that answers one line per entry rather than one field.
  def lines(*command)
    tool(*command).lines.map(&:chomp).reject(&:empty?)
  end

  # A tool whose output names paths runs under the UTF-8 locale the library uses, because a path is whatever bytes
  # the host keeps for it and it is the locale that decides whether those bytes can be written at all: under `LANG=C`
  # these tools print `/Volumes/Donne?es` for a volume named `Données`, and the comparison would then hide a library
  # that did the same.
  def localised(*command)
    IO.popen({ 'LC_ALL' => 'C.UTF-8' }, command, :err => File::NULL, &:read).to_s
      .force_encoding(Encoding::BINARY).strip
  end

  def localised_lines(*command)
    localised(*command).lines.map(&:chomp).reject(&:empty?)
  end

  # The figure a cgroup states, from the first file that holds a number. `memory.max` holds the word `max` on a host
  # with no limit set, which is not a number and not a cap.
  def cgroup_figure(*paths)
    paths.each do |path|
      next unless File.readable?(path)

      value = File.read(path).strip
      return Integer(value) if value.match?(/\A\d+\z/)
    end

    nil
  end

  # What `free -b` states for this host's memory, which is `/proc/meminfo`'s figure.
  def free_total
    tool('free', '-b')[/^Mem:\s+(\d+)/, 1].to_i
  end

  # The memory a container holds this process to, in bytes, or nil where nothing caps it. `free` reads
  # `/proc/meminfo`, which states the host's memory even where the process is held to 512 MiB, so on its own it would
  # compare a correct library with the wrong figure and fail inside any container. A cgroup limit at or above the
  # host's own total caps nothing, which is what a container given the whole host reports.
  def cgroup_limit(host_total)
    limit = cgroup_figure('/sys/fs/cgroup/memory.max', '/sys/fs/cgroup/memory/memory.limit_in_bytes')

    limit if limit && limit < host_total
  end

  # What a capped container can still hand out: its limit less what the cgroup has already charged to it.
  def cgroup_left(host_total)
    limit = cgroup_limit(host_total)
    used = cgroup_figure('/sys/fs/cgroup/memory.current', '/sys/fs/cgroup/memory/memory.usage_in_bytes')
    return unless limit && used

    limit - used
  end

  # The installed memory, which `free` states in bytes, `sysctl` in bytes on macOS and the Windows operating system
  # class in kilobytes. A container's limit is the smaller of the two figures, and is what its processes are held to.
  def platform_total_memory
    if System::OS.linux?
      [free_total, cgroup_limit(free_total)].compact.min
    elsif System::OS.osx? || System::OS.darwin?
      tool('sysctl', '-n', 'hw.memsize').to_i
    elsif System::OS.bsd?
      # hw.realmem is the figure a BSD host states for the memory it was given. hw.physmem, which the library reads, is
      # the same host's own count of what it can use, so it is not the independent answer this comparison needs.
      tool('sysctl', '-n', 'hw.realmem').to_i
    else
      windows_memory('TotalVisibleMemorySize').to_i * 1024
    end
  end

  # What the platform says is still available, which macOS answers only by reading page statistics and so is absent
  # here.
  def platform_available_memory
    if System::OS.linux?
      [tool('free', '-b')[/^Mem:.*?\s(\d+)\s*$/, 1].to_i, cgroup_left(free_total)].compact.min
    elsif System::OS.windows?
      windows_memory('FreePhysicalMemory').to_i * 1024
    end
  end

  def windows_memory(property)
    tool('powershell', '-NoProfile', '-NonInteractive', '-Command',
         "(Get-CimInstance Win32_OperatingSystem).#{property}")
  end

  # The boot moment the kernel gives this process, which `uptime -s` states on Linux and the boot time elsewhere. A
  # host whose uptime is masked to a container reports the container's start here, and so does the library, because
  # that is the figure the kernel gives the process.
  def platform_uptime
    if System::OS.linux?
      Time.now.to_i - Time.parse(tool('uptime', '-s')).to_i
    elsif System::OS.unix?
      Time.now.to_i - tool('sysctl', '-n', 'kern.boottime')[/sec = (\d+)/, 1].to_i
    else
      tool('powershell', '-NoProfile', '-NonInteractive', '-Command',
           '$os = Get-CimInstance Win32_OperatingSystem; [int]((Get-Date) - $os.LastBootUpTime).TotalSeconds').to_i
    end
  end

  # The three load averages as `uptime` prints them, which separates them with spaces on macOS and with commas on
  # Linux.
  def platform_load_averages
    return if System::OS.windows?

    numbers = tool('uptime').match(/load averages?:\s+([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/)

    numbers&.captures&.map(&:to_f)
  end

  # The mount points the platform lists, from a tool that is not the one the library reads. Every UNIX has `mount`,
  # and it writes a path as the bytes the kernel holds rather than in the escapes `findmnt` prints, so a name outside
  # ASCII is compared as the bytes it is.
  def platform_mount_points
    if System::OS.unix?
      # Linux states the filesystem type between the path and its options, and macOS goes straight to the options.
      localised_lines('mount').filter_map { |line| line[/ on (.+?)(?: type \S+)? \(/, 1] }
    else
      localised_lines('powershell', '-NoProfile', '-NonInteractive', '-Command',
                      '(Get-CimInstance Win32_LogicalDisk).DeviceID')
    end
  end

  def strip_root(point)
    point.sub(%r{/+\z}, '')
  end

  # The one change the library makes to a name it answers: bytes that are not UTF-8 are replaced, because a caller
  # cannot be handed a String that raises when it is printed. The platform's own answer is put through the same
  # replacement so that a mount named in a charset that is not UTF-8 is compared as the library has to answer it;
  # nothing else is normalised, so a name in the user's own alphabet is compared letter for letter.
  def named(point)
    point.dup.force_encoding(Encoding::UTF_8).scrub
  end

  it 'reports the CPU count the platform reports' do
    expect(System::CPU.count).to eq(Integer(platform_count[/\d+/]))
  end

  it 'reports the usable CPU count the platform reports' do
    expect(System::CPU.usable).to eq(Integer(platform_usable_count[/\d+/]))
  end

  it 'reports the operating system the platform reports' do
    expect(platform_name).to include(System::OS.name)
  end

  # The installed total is fixed at boot, so the two readings have to agree rather than nearly. A BSD host states it
  # twice, as the memory it was given and the memory it can use, and the kernel's own reservations sit between the two,
  # so there the comparison allows for them.
  it 'reports the total memory the platform reports' do
    theirs = platform_total_memory

    if System::OS.bsd?
      expect(System::Memory.total_bytes).to be_within(theirs / 100).of(theirs)
    else
      expect(System::Memory.total_bytes).to eq(theirs)
    end
  end

  # What is available moves as the host hands out pages, so the two readings are a moment apart. On a Linux host both
  # read the same file within milliseconds: over twenty pairs on a busy 48 GiB host they differed by at most 0.75 MiB,
  # and this allowance is ten times that.
  #
  # Windows is the other case: each reading starts its own PowerShell, about a second apart, and memory moves across
  # the whole runner in between. Two measurements bound the allowance rather than a figure picked here: the audit saw
  # 18 MiB of a 16 GB host move between a pair of readings, and a busy runner has since moved it by 90 MiB. One per
  # cent of the installed total covers both by a wide margin, and it is still two orders of magnitude below the
  # mistake this example exists to catch: a container's 256 MiB answering as its host's 40 GiB.
  it 'reports the available memory the platform reports, to within what moved between the two readings' do
    platform = platform_available_memory

    skip 'macOS states no available figure' if platform.nil?

    ours = System::Memory.available_bytes

    expect(ours).not_to be_nil

    allowance = System::OS.windows? ? System::Memory.total_bytes / 100 : 8 * 1024 * 1024

    expect((ours - platform).abs).to be <= allowance
  end

  # Both readings come from the same clock a fraction of a second apart, each truncated to a whole second.
  it 'reports the uptime the platform reports' do
    expect((System::Uptime.seconds - platform_uptime).abs).to be <= 2
  end

  # The load average decays over minutes, so the same figure read twice within milliseconds cannot differ by more than
  # its second decimal place: twenty pairs on this host agreed exactly. The comparison allows 0.015 rather than 0.01
  # because two readings are taken a moment apart and a kernel's own rounding lands on the boundary: an Alpine host
  # answered 0.010000000000000009 against an answer of 0. Windows keeps no such figure at all.
  it 'reports the load averages the platform reports' do
    ours = [System::LoadAverage.one_minute, System::LoadAverage.five_minutes, System::LoadAverage.fifteen_minutes]

    if System::OS.unix?
      expect(ours.zip(platform_load_averages).map { |mine, theirs| (mine - theirs).abs }).to all(be <= 0.015)
    else
      expect(ours).to eq([nil, nil, nil])
    end
  end

  # The drive list is what a Windows caller joins a path to, and a drive substituted for a directory or mapped to a
  # network share is in it: the volume manager's table lists neither, so a table built from it answered fewer drives
  # than the host has. Both directions are compared, so a missing drive and an invented one both fail here.
  it 'reports the drives Windows lists, substituted and mapped ones among them' do
    skip 'only Windows keeps a drive list' unless System::OS.windows?

    ours = System::Filesystem.mounts.map { |mount| named(strip_root(mount.path)) }
    theirs = platform_mount_points.map { |point| named(strip_root(point)) }

    expect(ours - theirs).to be_empty
    expect(theirs - ours).to be_empty
  end

  # `findmnt` and `mount` list every filesystem the kernel has, including the ones `df` leaves out, so the check is
  # that nothing this library reports is invented.
  it 'reports a mount point for every mount the platform lists' do
    ours = System::Filesystem.mounts.map { |mount| named(strip_root(mount.path)) }
    theirs = platform_mount_points.map { |point| named(strip_root(point)) }

    expect(ours).to include('') if System::OS.unix?
    expect(ours - theirs).to be_empty
  end

  # A volume whose name is in the user's own alphabet is where the locale shows: under `LANG=C` macOS `df` printed
  # `/Volumes/Donne?es` for a volume named `Données`, a path that exists nowhere, and the ASCII skeleton this file
  # used to compare put that beyond the check. The image is attached under that name and read while it is mounted.
  #
  # The name is written the way a macOS volume keeps it, with the accent as a character of its own, which is the form
  # the host stores and mounts, so the path is compared with the bytes the host itself holds.
  it 'reports a mount point named in the user\'s own alphabet, as it is named', :slow do
    skip 'only macOS mounts a disk image under a volume name' unless System::OS.osx?

    volume = "Donne\u0301es"

    Dir.mktmpdir('system-volume') do |directory|
      image = File.join(directory, 'accent.dmg')

      localised('hdiutil', 'create', '-size', '1m', '-fs', 'HFS+', '-volname', volume, image)

      begin
        localised('hdiutil', 'attach', image)

        expect(System::Filesystem.mounts.map(&:path)).to include("/Volumes/#{volume}")
      ensure
        localised('hdiutil', 'detach', "/Volumes/#{volume}", '-force')
      end
    end
  end

  # GNU df can state the same size in bytes, which is the one reading that shows a 1024 multiply went the right way.
  it 'reports the size of the root filesystem in the bytes GNU df states' do
    skip 'only GNU df states bytes' unless System::OS.linux? && tool('df', '--version').include?('GNU')

    root = System::Filesystem.mounts.find { |mount| mount.path == '/' }

    expect(root.size_bytes).to eq(tool('df', '-B1', '--output=size', '/').lines.last.to_i)
  end
end
