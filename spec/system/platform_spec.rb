# frozen_string_literal: true

require 'spec_helper'
require 'time'
require 'tmpdir'

# The fixture examples pin what each path parses, on every runner. This one asks the platform's own tool for the same
# answers, so a parser that drifts from the platform it describes is caught on that platform itself.
RSpec.describe 'the platform the suite runs on' do
  include PlatformReadings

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

  # The name the platform reports, from the kernel it states. A Mac answers one name rather than a pair: 0.1.3 read
  # `Mac OS X` there, and the only Darwin host this suite runs on is macOS, so an answer of `:darwin` is the bare kernel
  # this host is not. The kernel is handed in rather than read, so an example can feed the pair that used to be
  # accepted and see it refused.
  def platform_name(kernel = uname)
    case kernel
    when 'Linux' then [:linux]
    when 'Darwin' then [:osx]
    when /\A(Free|Open|Net)BSD\z/ then [:bsd]
    when 'SunOS' then [:solaris]
    else [ENV['OS'] == 'Windows_NT' ? :windows : :unknown]
    end
  end

  # The flavour the kernel names, which is the half of the answer the family folds away. A kernel that names none of the
  # three answers nothing rather than the nearest guess: a guess would agree with a library that guessed the same way.
  def platform_flavour(kernel = uname)
    { 'FreeBSD' => :freebsd, 'OpenBSD' => :openbsd, 'NetBSD' => :netbsd }[kernel]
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

  # What `lscpu` prints per CPU, as rows of CPU, CORE, SOCKET and MHZ, or nil on a host without it. Its comment banner
  # and its column heading are not rows, so a line whose first field is not a number is dropped.
  def lscpu_rows
    rows = lines('lscpu', '--parse=CPU,CORE,SOCKET,MHZ').map { |line| line.split(',') }
    rows.select { |fields| fields.first.to_s.match?(/\A\d+\z/) }
  rescue SystemCallError
    nil
  end

  # The topology the kernel states for one CPU, in the directory the kernel keeps for it, or nil where this host
  # states none: a container without `/sys` mounted, or a kernel that names no topology for that CPU.
  def sysfs_topology(index)
    directory = "/sys/devices/system/cpu/cpu#{index}/topology"

    [Integer(File.read(File.join(directory, 'core_id'))),
     Integer(File.read(File.join(directory, 'physical_package_id')))]
  rescue SystemCallError, ArgumentError
    nil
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

  # What `free` states for one field of its first row, in bytes: the total, or with `last`, the figure in its last
  # column.
  #
  # The unit is read rather than asked for. `-b` is a procps extension, and a `free` without it prints the same table
  # in kB while the flag looks honoured, because this run sends its stderr to `/dev/null`: on 20 Dec a BusyBox
  # userland answered 47,728,485, the oracle read it as bytes, and the library was right. Every `free` states KiB
  # when asked for nothing, so the figure is read at that unit and scaled here.
  def free_bytes(stated, last: false)
    figure = last ? stated[/^Mem:.*?\s(\d+)\s*$/, 1] : stated[/^Mem:\s+(\d+)/, 1]

    figure && (Integer(figure) * 1024)
  end

  # Whether the table states an available column at all. The last field of a `free` that has none is the cache, which is
  # memory the kernel can hand out only by evicting it, so reading that field as the memory left would compare the wrong
  # quantity rather than fail.
  def free_states_available?(stated)
    stated.lines.first.to_s.split.last == 'available'
  end

  # What `free` states for this host's memory, which is `/proc/meminfo`'s figure.
  def free_total
    free_bytes(tool('free'))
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

  # The installed memory, which `free` states in kilobytes, `sysctl` in bytes on macOS and the Windows operating system
  # class in kilobytes. A container's limit is the smaller of the two figures, and is what its processes are held to.
  def platform_total_memory
    if System::OS.linux?
      host = free_total
      return if host.nil?

      [host, cgroup_limit(host)].compact.min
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
      host = free_total
      stated = tool('free')
      return if host.nil? || !free_states_available?(stated)

      [free_bytes(stated, :last => true), cgroup_left(host)].compact.min
    elsif System::OS.osx?
      macos_available_memory
    elsif System::OS.windows?
      windows_memory('FreePhysicalMemory').to_i * 1024
    end
  end

  # macOS states no available figure of its own, so this is the same four counters read through `vm_stat` again, in the
  # page size the kernel's own `hw.pagesize` states rather than the one `vm_stat`'s header states: a library that
  # assumed a page size would agree with a header of its own printing and disagree with a host that counts pages at the
  # other size, which is what an Intel Mac is.
  def macos_available_memory
    counters = tool('vm_stat')
    return if counters.empty?

    pages = ['Pages free', 'Pages inactive', 'Pages speculative', 'Pages purgeable']
            .sum { |label| counters[/^#{label}:\s+(\d+)/, 1].to_i }

    pages * Integer(tool('sysctl', '-n', 'hw.pagesize'))
  end

  def windows_memory(property)
    tool('powershell', '-NoProfile', '-NonInteractive', '-Command',
         "(Get-CimInstance Win32_OperatingSystem).#{property}")
  end

  # What the Windows counter set states for each processor, read through `Get-Counter` rather than through `typeperf`:
  # the same counters through another interface, so a parse this library got wrong cannot agree with itself here. The
  # instance arrives as `0,0` where the counter path spells it `(0,0)`, which is the same pair, and the set's `_total`
  # sample names no processor.
  def windows_processor_frequencies
    query = '(Get-Counter "\Processor Information(*)\Processor Frequency").CounterSamples | ' \
            'ForEach-Object { "$($_.InstanceName) $($_.CookedValue)" }'

    lines('powershell', '-NoProfile', '-NonInteractive', '-Command', query).filter_map do |line|
      pair, mhz = line.split

      [pair.scan(/\d+/).map(&:to_i), mhz.to_f] if pair.to_s.match?(/\A\d+,\d+\z/)
    end.sort
  end

  # The boot moment the kernel gives this process, which `uptime -s` states on Linux and the boot time elsewhere. A
  # host whose uptime is masked to a container reports the container's start here, and so does the library, because
  # that is the figure the kernel gives the process.
  def platform_uptime
    if System::OS.linux?
      uptime_from_boot_time(tool('uptime', '-s'))
    elsif System::OS.unix?
      Time.now.to_i - tool('sysctl', '-n', 'kern.boottime')[/sec = (\d+)/, 1].to_i
    else
      tool('powershell', '-NoProfile', '-NonInteractive', '-Command',
           '$os = Get-CimInstance Win32_OperatingSystem; [int]((Get-Date) - $os.LastBootUpTime).TotalSeconds').to_i
    end
  end

  # The uptime a stated boot moment answers, or nil where the tool stated no boot moment.
  #
  # `-s` is a procps extension, and a tool without it prints its ordinary line, which `Time.parse` would read a clock
  # out of: on 20 Dec a BusyBox `uptime` answered ` 22:31:04 up 32 days, ...` and the oracle turned the time of day
  # into a boot time no tool stated. So a boot moment has to arrive as a date, and a host whose tool states none states
  # no uptime rather than a wrong one.
  def uptime_from_boot_time(stated)
    return unless stated.match?(/\A\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}\z/)

    Time.now.to_i - Time.parse(stated).to_i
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

  # The device the kernel names for each mount point, from the table this library parses rather than from the reader
  # that parses it, so a parse that took the point for the device shows.
  def platform_mount_devices
    return {} unless System::OS.unix?

    System::OS.linux? ? linux_mount_devices : mount_devices
  end

  # The device of every mount as the kernel states it. `df` states this field, and Linux resolves the name before its
  # `mount` prints it: one runner mounted its root from `/dev/root`, which `df` states and this library answers, while
  # `mount` printed `/dev/nvme0n1p1`, the partition behind that name.
  def linux_mount_devices
    File.readlines('/proc/self/mounts').filter_map do |line|
      device, point = line.split

      [named(strip_root(point)), named(device)] if point
    end.to_h
  end

  # macOS and the BSDs print the field as the kernel holds it, and `df` reads the same one, so their own `mount` is the
  # answer. A row of its output is the device, `on`, and the point.
  def mount_devices
    localised_lines('mount').filter_map do |line|
      match = line.match(/\A(?<device>.+?) on (?<point>.+?)(?: type \S+)? \(/)

      [named(strip_root(match[:point])), named(match[:device])] if match
    end.to_h
  end

  # The size the kernel states for each mount, in bytes, from `findmnt`, which reads `/proc/self/mountinfo` rather than
  # the table this library reads. `-l` lists one mount on each line rather than as a tree, and `-b` states bytes, so a
  # parse that took the used figure for the size, or a block count for bytes, disagrees here.
  def platform_mount_sizes
    lines('findmnt', '-b', '-l', '-o', 'TARGET,SIZE').filter_map do |line|
      point, size = line.split

      [named(strip_root(point)), Integer(size)] if size.to_s.match?(/\A\d+\z/)
    end.to_h
  rescue SystemCallError
    {}
  end

  # The space available on each mount as `findmnt` states it, in bytes: the same `-b` figures the size example reads,
  # with the column `df` prints as available, which is what an unprivileged process may still write.
  def platform_mount_available
    lines('findmnt', '-b', '-l', '-o', 'TARGET,AVAIL').filter_map do |line|
      point, available = line.split

      [named(strip_root(point)), Integer(available)] if available.to_s.match?(/\A\d+\z/)
    end.to_h
  rescue SystemCallError
    {}
  end

  # The space available on each mount as a Mac's `df -P` states it, in its own 512-byte blocks, read from the third
  # numeric column the way the size is read from the second.
  def mac_mount_available
    rows = lines('df', '-P')
    unit = rows.first.to_s[/\A\S+\s+(\d+)-blocks/, 1]
    return {} if unit.nil?

    rows.filter_map do |line|
      match = line.match(/\A.+?\s+\d+\s+\d+\s+(?<blocks>\d+)\s+\d+%\s+(?<point>.+)\z/)

      [named(strip_root(match[:point])), Integer(match[:blocks]) * Integer(unit)] if match
    end.to_h
  rescue SystemCallError
    {}
  end

  # The space remaining on each drive's volume as Windows states it, keyed by the drive letter as the library answers
  # its device. A drive with no volume behind it states none here, as it states no size, so it is left out.
  def platform_drive_available
    query = 'Get-Volume | Where-Object DriveLetter | ' \
            'ForEach-Object { "$($_.DriveLetter):|$($_.SizeRemaining)" }'

    lines('powershell', '-NoProfile', '-NonInteractive', '-Command', query).filter_map do |line|
      device, available = line.split('|')

      [device, Integer(available)] if available.to_s.match?(/\A\d+\z/)
    end.to_h
  rescue SystemCallError
    {}
  end

  # The size Windows states for each drive's volume, from the class the drive list is read from. A drive substituted
  # for a directory or mapped to a share has no volume behind its letter and states no size here either, so it is left
  # out rather than compared against nothing.
  def platform_drive_sizes
    query = '(Get-CimInstance Win32_LogicalDisk) | ForEach-Object { "$($_.DeviceID)|$($_.Size)" }'

    lines('powershell', '-NoProfile', '-NonInteractive', '-Command', query).filter_map do |line|
      device, size = line.split('|')

      [device, Integer(size)] if size.to_s.match?(/\A\d+\z/)
    end.to_h
  rescue SystemCallError
    {}
  end

  # The size a Mac states for each mount, in bytes, from `df -P`: without `-k` a Mac prints a whole number of 512-byte
  # blocks, and the header states the unit the host chose, so it is read from there rather than assumed. The mount
  # point is the last column and may hold a space, and the capacity before it is the only column that carries a `%`, so
  # the row is anchored on that rather than split.
  def mac_mount_sizes
    rows = lines('df', '-P')
    unit = rows.first.to_s[/\A\S+\s+(\d+)-blocks/, 1]
    return {} if unit.nil?

    rows.filter_map do |line|
      match = line.match(/\A.+?\s+(?<blocks>\d+)\s+\d+\s+\d+\s+\d+%\s+(?<point>.+)\z/)

      [named(strip_root(match[:point])), Integer(match[:blocks]) * Integer(unit)] if match
    end.to_h
  rescue SystemCallError
    {}
  end

  def strip_root(point)
    point.sub(%r{/+\z}, '')
  end

  # The row the platform states for one path, in the figures the library answers: `df -kP <path>` prints its header and
  # the row of the filesystem that path is on, and Windows states the size and remaining space of the volume behind the
  # path's drive letter. nil where the tool stated no row.
  def platform_path_usage(path)
    System::OS.windows? ? windows_path_usage(path) : df_path_usage(path)
  end

  # A `df -kP` row, whose device and mount point can each hold a space and whose numbers can each be a dash.
  # The one row `df -kP <path>` prints for a path, in bytes, or nil where the tool printed none.
  def df_path_usage(path)
    row = /\A(?<device>.+)\s+(?<blocks>\d+|-)\s+(?<used>\d+|-)\s+(?<available>\d+|-)\s+(?:\d+%|-)\s+(?<point>.+)\z/
    lines('df', '-kP', path).each do |line|
      match = line.match(row)
      next unless match && match[:blocks] != '-'

      return { :device => match[:device].strip, :path => match[:point].strip,
               :size_bytes => Integer(match[:blocks]) * 1024,
               :available_bytes => match[:available] == '-' ? nil : Integer(match[:available]) * 1024 }
    end

    nil
  end

  # The size and remaining space of the volume behind a path's drive letter, or nil where the path names no drive or
  # the volume states neither figure.
  def windows_path_usage(path)
    letter = File.expand_path(path)[/\A([A-Za-z]):/, 1]
    return if letter.nil?

    query = %(Get-Volume -DriveLetter #{letter} | ForEach-Object { "$($_.Size)|$($_.SizeRemaining)" })
    size, remaining = tool('powershell', '-NoProfile', '-NonInteractive', '-Command', query).split('|')
    return unless size.to_s.match?(/\A\d+\z/) && remaining.to_s.match?(/\A\d+\z/)

    { :device => "#{letter}:", :path => "#{letter}:/", :size_bytes => Integer(size),
      :available_bytes => Integer(remaining) }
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

  # The machine this host is, as the platform states it: `uname -m` on every UNIX, and the variable Windows sets for
  # its own architecture on Windows, both read through a tool the platform ships.
  def platform_architecture_name
    if System::OS.windows?
      tool('powershell', '-NoProfile', '-NonInteractive', '-Command', '$env:PROCESSOR_ARCHITECTURE')
    else
      tool('uname', '-m')
    end
  end

  # The table the library folds machine names through, written out here rather than read from the library, so an
  # oracle that agreed with a broken table would have to be broken the same way by hand.
  def architecture_of_name(name)
    {
      'x86_64' => :x86_64, 'amd64' => :x86_64, 'AMD64' => :x86_64, 'x64' => :x86_64,
      'aarch64' => :arm64, 'arm64' => :arm64, 'ARM64' => :arm64,
      'i386' => :x86, 'i486' => :x86, 'i586' => :x86, 'i686' => :x86, 'x86' => :x86,
      'armv6l' => :arm, 'armv7l' => :arm, 'arm' => :arm
    }.fetch(name, name.downcase.to_sym)
  end

  it 'reports the architecture the platform reports' do
    stated = platform_architecture_name
    skip 'this host states no machine name' if stated.empty?

    expect(System::CPU.architecture).to eq(architecture_of_name(stated))
  end

  # Whether this process is emulated, as the platform states it. macOS keeps `sysctl.proc_translated` for exactly this
  # question. Windows names the machine in a processor's `Architecture` code and names the process's own architecture
  # in `PROCESSOR_ARCHITECTURE`, so a process on an ARM64 machine whose architecture is not ARM64 is the emulated one;
  # `PROCESSOR_ARCHITEW6432` names the native machine for a process the platform translates. Linux and the BSDs report
  # the emulated machine to `uname` and state nothing else, so they answer nil.
  #
  # The translated cell, `An x64 Ruby on Windows on Arm`, answers true; every other Windows and macOS cell answers
  # false, and every Linux and BSD cell answers nil.
  def powershell(script)
    tool('powershell', '-NoProfile', '-NonInteractive', '-Command', script)
  end

  def platform_translated?
    if System::OS.osx?
      tool('sysctl', '-n', 'sysctl.proc_translated').strip == '1'
    elsif System::OS.windows?
      machine = powershell('(Get-CimInstance Win32_Processor).Architecture').to_i
      own = powershell('$env:PROCESSOR_ARCHITECTURE').to_s.strip
      native = powershell('$env:PROCESSOR_ARCHITEW6432').to_s.strip
      machine == 12 && own.match?(/\A(AMD64|x86)\z/i) && native.match?(/\AARM64\z/i)
    end
  end

  it 'reports whether this process is translated, as the platform states' do
    if System::OS.linux? || (System::OS.unix? && !System::OS.osx?)
      expect(System::CPU.translated?).to be_nil
    else
      expect(System::CPU.translated?).to eq(platform_translated?)
    end
  end

  it 'reports the usable CPU count the platform reports' do
    expect(System::CPU.usable).to eq(Integer(platform_usable_count[/\d+/]))
  end

  # What a cgroup states as a CPU quota, read here rather than through the library. Version 2 holds `"<quota> <period>"`
  # in `cpu.max`, or `max` for no limit, along the path `/proc/self/cgroup` names on its `0::` line; version 1 holds two
  # files, with `-1` for no limit, under the `cpu,cpuacct` or `cpu` mount. A parent's limit binds its children, so the
  # smallest quota in the chain is the answer, and version 2 is asked first.
  def platform_cpu_quota
    return unless System::OS.linux?

    path = File.read('/proc/self/cgroup')[/^0::(.*)$/, 1]

    (path && version_two_quota(path)) || version_one_quota
  rescue SystemCallError
    nil
  end

  # `cat` reads the file as the kernel wrote it, in a shell, so the figure compared is the host's own and not a second
  # parse of the same file.
  def cat(path)
    tool('sh', '-c', "cat #{path} 2>/dev/null")
  end

  def version_two_quota(path)
    chain(path).filter_map do |directory|
      quota, period = cat(File.join(directory, 'cpu.max')).split
      next if quota.nil? || quota == 'max'

      quota.to_f / Integer(period)
    end.min
  end

  def version_one_quota
    path = cpu_controller_path
    root = %w[/sys/fs/cgroup/cpu,cpuacct /sys/fs/cgroup/cpu].find { |candidate| File.directory?(candidate) }
    return unless path && root

    chain(path, root).filter_map { |directory| version_one_share(directory) }.min
  end

  # The path on the line of `/proc/self/cgroup` whose controllers name `cpu`.
  def cpu_controller_path
    line = File.read('/proc/self/cgroup').lines.find do |candidate|
      candidate.split(':', 3)[1].to_s.split(',').include?('cpu')
    end
    return unless line

    line.split(':', 3)[2].to_s.strip
  end

  # Version 1 states no limit as -1, which is not a figure to divide.
  def version_one_share(directory)
    quota = cat(File.join(directory, 'cpu.cfs_quota_us')).strip
    period = cat(File.join(directory, 'cpu.cfs_period_us')).strip
    return unless quota.match?(/\A\d+\z/) && period.match?(/\A\d+\z/) && Integer(period).positive?

    quota.to_f / Integer(period)
  end

  def chain(path, root = '/sys/fs/cgroup')
    parts = path.to_s.split('/').reject(&:empty?)

    parts.length.downto(0).map { |depth| File.join(root, *parts.first(depth)) }
  end

  # The quota is the host's, and the count a caller sizes a pool from is it rounded up, kept to the cpuset and never
  # below one. A host that states no quota answers nil there and the cpuset here.
  it 'reports the CPU quota the cgroup states' do
    quota = platform_cpu_quota
    usable = Integer(platform_usable_count[/\d+/])

    expect(System::CPU.quota).to eq(quota)
    expect(System::CPU.available).to eq(quota ? quota.ceil.clamp(1, usable) : usable)
  end

  # The list is one entry per CPU the platform reports, which is the one part of it every platform can state.
  # The physical core count the platform states, read from the tool that states it: lscpu's topology on Linux, where
  # the number of distinct (CORE, SOCKET) pairs is the count even though lscpu renumbers the cores; the cores macOS
  # states in its hardware profile; kern.smp.cores on FreeBSD; and the per-socket `NumberOfCores` sum on Windows. A
  # Linux host with no lscpu, which is the Alpine image, states none this way and is skipped by name.
  it 'reports the physical cores the platform reports' do
    if System::OS.linux?
      rows = lscpu_rows
      skip 'this host has no lscpu, so it states no per-CPU topology' if rows.nil? || rows.empty?

      pairs = rows.map { |fields| [fields[1], fields[2]] }.uniq

      expect(System::CPU.physical).to eq(pairs.length)
    elsif System::OS.osx?
      line = tool('system_profiler', 'SPHardwareDataType')[/Total Number of Cores:\s*(\d+)/, 1]
      skip 'system_profiler states no core count' unless line

      expect(System::CPU.physical).to eq(Integer(line))
    elsif System::OS.windows?
      expect(System::CPU.physical).to eq(Integer(windows_physical))
    else
      skip 'only FreeBSD states kern.smp.cores' unless System::OS.freebsd?

      expect(System::CPU.physical).to eq(Integer(tool('sysctl', '-n', 'kern.smp.cores')))
    end
  end

  # The physical cores Windows installs, one figure per socket, summed.
  def windows_physical
    query = '(Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfCores -Sum).Sum'

    tool('powershell', '-NoProfile', '-NonInteractive', '-Command', query)
  end

  it 'reports one core for each CPU the platform reports' do
    expect(System::CPU.cores.length).to eq(Integer(platform_count[/\d+/]))
  end

  # Linux is the only platform that states a per-core topology, and the kernel states it through two interfaces: the
  # `/proc/cpuinfo` block this library parses, and each CPU's own sysfs directory. They are the same two fields
  # through different files, so a parse that slipped a block boundary, read another key or answered the first block's
  # pair on every core disagrees here.
  #
  # `lscpu` is not the oracle for this: its `CORE` column renumbers the cores contiguously rather than stating the
  # kernel's own id, which this host shows, where CPU 3's `core id` is 4 and `lscpu` prints 3 for the same CPU. The
  # example this replaced read `rows.first`, where the two numberings coincide at 0.
  it 'reports the physical core and package the kernel states for each CPU, in its own directory' do
    skip 'not a Linux host' unless System::OS.linux?

    cores = System::CPU.cores
    theirs = cores.filter_map do |core|
      topology = sysfs_topology(core.index)

      [core.index, topology] if topology
    end.to_h
    skip 'this host states no per-CPU topology' if theirs.empty?

    ours = cores.to_h { |core| [core.index, [core.core_id, core.physical_id]] }

    expect(agreed_table(ours, theirs, 'physical core and package')).to be_empty
  end

  # A speed is live, so it is not compared as an equality with a reading taken beside it: this host read 1653.952 MHz
  # from a core while lscpu stated 2861 to 2895 for the same core a moment later, which is the governor scaling it
  # rather than either side being wrong. What the platform can prove is that it states a speed for that core and that
  # this library answers one, and the exact parse is held by the captured `/proc/cpuinfo` example instead.
  it 'answers a speed for each core the platform states one for' do
    skip 'not a Linux host' unless System::OS.linux?
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    rows = lscpu_rows
    skip 'this host has no lscpu, or it printed no per-CPU rows' if rows.nil? || rows.empty?

    stated = rows.select do |fields|
      Float(fields[3].to_s, :exception => false)&.positive?
    end.map(&:first)
    skip 'lscpu states no per-CPU speed' if stated.empty?

    cores = System::CPU.cores
    stated.each do |index|
      expect(cores.fetch(Integer(index)).mhz).to be_a(Float).and be > 0
    end
  end

  # Windows states a processor's speed as a counter reading rather than a property, so it is a live figure and the
  # comparison is a bound rather than an equality: the platform is read on both sides of this library's answer, and
  # each processor's reading has to lie between the two. Sorting the pair on both sides is what pairs them, since a
  # core's position in the list is its place in that order. The slack is the counter's own resolution, one MHz. A host
  # whose counter set will not open states nothing for the library to answer, so that host is skipped rather than
  # passed, which the fixture examples cover where this one cannot.
  it 'reports the speed Windows states for each processor, within the readings that bound it' do
    skip 'only Windows names a processor through a counter set' unless System::OS.windows?
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    announced = -> { windows_processor_frequencies.map(&:last) }

    skip 'this host will not open the counter set' if announced.call.empty?

    bounds = between_platform_readings(announced, 1.0) { System::CPU.cores.map(&:mhz) }

    expect(bounds.length).to eq(System::CPU.cores.length)
    bounds.each { |ours, low, high| expect(ours).to be_between(low, high) }
  end

  it 'reports the operating system the platform reports' do
    expect(platform_name).to include(System::OS.name)
  end

  # The distribution is the host's own os-release file, and the shell that specification writes for is the reference for
  # what it states: the file is sourced rather than parsed again here, so a parse this library got wrong cannot agree
  # with a second copy of the same mistake. A host that keeps no file answers nil, which is macOS and Windows.
  it 'reports the distribution os-release names, as the shell reads it' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    # A host that keeps no file has nothing for a shell to read, and the library answers nil there.
    if File.exist?('/etc/os-release') || File.exist?('/usr/lib/os-release')
      script = 'if [ -f /etc/os-release ]; then . /etc/os-release; else . /usr/lib/os-release; fi; ' \
               'printf "%s|%s" "$ID" "$ID_LIKE"'
      id, like = tool('sh', '-c', script).split('|', 2)

      expect(System::OS.distribution).to eq(id.empty? ? nil : id.to_sym)
      expect(System::OS.distribution_like).to eq(like.to_s.split.map(&:to_sym))
    else
      expect(System::OS.distribution).to be_nil
    end
  end

  # The product version is the one people name a release by, and each platform states it in its own place. Linux and
  # FreeBSD state it as `VERSION_ID` in the same os-release file the distribution example sources; a Mac keeps it in
  # the plist `sw_vers` reads, which `plutil` extracts here rather than running `sw_vers` a second time; Windows states
  # it on the version line of `ver`, in more components than the library answers. A host that states none answers nil.
  it 'reports the operating system version the platform reports' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    if System::OS.linux? || System::OS.freebsd?
      stated =
        if File.exist?('/etc/os-release') || File.exist?('/usr/lib/os-release')
          script = 'if [ -f /etc/os-release ]; then . /etc/os-release; else . /usr/lib/os-release; fi; ' \
                   'printf "%s" "$VERSION_ID"'
          tool('sh', '-c', script)
        end

      expect(System::OS.version).to eq(stated.to_s.empty? ? nil : stated)
    elsif System::OS.osx?
      stated = tool('plutil', '-extract', 'ProductVersion', 'raw',
                    '/System/Library/CoreServices/SystemVersion.plist')

      expect(System::OS.version).to eq(stated.empty? ? nil : stated)
    elsif System::OS.windows?
      # `ver` prints `Microsoft Windows [Version 10.0.26100.2605]`, whose first three components are the release and
      # build the library answers.
      stated = tool('cmd', '/c', 'ver')[/\[Version ([\d.]+)\]/, 1]
      skip 'this host states no version line' if stated.nil?

      expect(System::OS.version).to eq(stated.split('.').first(3).join('.'))
    else
      expect(System::OS.version).to be_nil
    end
  end

  # The pair this answer used to accept is the fault it hid: `:osx` and `:darwin` both passed on a Mac, so an
  # interpreter that lost the first for the second stayed green. Handed the kernel a Mac states, the oracle names one.
  it 'refuses :darwin as the name of a Darwin host' do
    expect(platform_name('Darwin')).to eq([:osx])
    expect(platform_name('Darwin')).not_to include(:darwin)
  end

  # `:bsd` was asserted only through strings the suite injects, so the one host that runs on a BSD could answer `false`
  # and stay green: the memory example above reads this predicate only to choose which comparison to make, and a false
  # answer chose the Windows branch rather than failing. Every host states the answer in its kernel, so a Linux host
  # answering `true` is held here as firmly as a FreeBSD host answering `false`.
  it 'answers whether the kernel is a BSD' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    expect(System::OS.bsd?).to eq(platform_name.include?(:bsd))
  end

  # `unix?` is asserted through a shape, a hand-written table over every type and presented hosts, and all three are
  # written from the documentation the answer is read from, so the kernel of the host actually running was never asked.
  # The four families `platform_name` names from `uname -s` are the ones this predicate answers for, and a Windows host
  # carries no `uname` at all; a Cygwin host is the one shape whose kernel string is a Windows one and whose answer is
  # still true, which the predicate documents, so its own prefix is read here rather than left out.
  it 'answers whether the kernel names a UNIX' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    kernel = uname.to_s
    named = %i[linux osx bsd solaris].any? { |family| platform_name(kernel).include?(family) }

    expect(System::OS.unix?).to eq(named || kernel.start_with?('CYGWIN'))
  end

  # The flavour was asserted the same way, so a host answering `:openbsd` where its kernel says `FreeBSD` stayed green
  # on the only host that could have shown it. The kernel is read here instead, and only a BSD states one of the three.
  it 'names the flavour the kernel names' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    theirs = platform_flavour
    skip "this host's kernel names no BSD" if theirs.nil?

    expect(System::OS.flavour).to eq(theirs)
  end

  # An oracle that took any of the three flavours for any kernel would find none of them wrong, which is how the fault
  # survived: this one names exactly one, and names none for a kernel that is not a BSD rather than the nearest.
  it 'names one flavour for a kernel a BSD states, and none for any other' do
    expect(%w[FreeBSD OpenBSD NetBSD].map { |kernel| platform_flavour(kernel) }).to eq(%i[freebsd openbsd netbsd])
    expect(platform_flavour('Linux')).to be_nil
  end

  # The installed total is fixed at boot, so the two readings have to agree rather than nearly. A BSD host states it
  # twice, as the memory it was given and the memory it can use, and the kernel's own reservations sit between the two,
  # so there the comparison allows for them.
  it 'reports the total memory the platform reports' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    theirs = platform_total_memory

    if System::OS.bsd?
      expect(System::Memory.total_bytes).to be_within(theirs / 100).of(theirs)
    else
      expect(System::Memory.total_bytes).to eq(theirs)
    end
  end

  # What is available moves as the host hands out pages, so the platform's tool is read on both sides of this library's
  # answer and the answer has to lie between the two readings. The slack is what the two figures were measured to
  # disagree by when each read the same source: on a Linux host the widest disagreement over twenty pairs on a busy
  # 48 GiB machine was 0.75 MiB, and this allows 8 MiB, ten times that. Windows and macOS are the other case: each
  # reading starts its own child, about a second apart, and memory moves across the whole runner in between, so one per
  # cent of the installed total covers both there. Either way it stays two orders of magnitude below the mistake this
  # example exists to catch: a container's 256 MiB answering as its host's 40 GiB.
  it 'reports the available memory the platform reports, within the two readings that bound it' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    announced = -> { platform_available_memory }

    skip 'this host states no available figure' if announced.call.nil?

    allowance = System::OS.linux? ? 8 * 1024 * 1024 : System::Memory.total_bytes / 100
    (ours, low, high), = between_platform_readings(announced, allowance) { System::Memory.available_bytes }

    expect(ours).not_to be_nil
    expect(ours).to be_between(low, high)
  end

  # Both sides read the same boot moment, which does not move, but each truncates a different end of it to a whole
  # second: the tool prints the boot second and this library truncates the uptime, so the two can be nearly two seconds
  # apart on a host whose boot fell inside a second. Reading the tool on both sides also covers a clock that ticked
  # between them.
  it 'reports the uptime the platform reports' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    skip 'this host states no boot time for its uptime' if platform_uptime.nil?

    (ours, low, high), = between_platform_readings(-> { platform_uptime }, 2) { System::Uptime.seconds }

    expect(ours).to be_between(low, high)
  end

  # The load average decays over minutes, so the figure moves while it is being asked, and a distance from one reading
  # is a race: on FreeBSD a right answer failed because the live load moved 0.02 between the two reads. The platform's
  # `uptime` is therefore read on both sides of this library's answer and the answer has to lie between the two, which
  # no host can move out of while it is asked.
  #
  # The three answers have to be read *between* those two readings, not before them. Read first, they are outside the
  # interval: a kernel recomputes the figure on its own five-second tick, so a host whose load moved at a tick in
  # between answered below both of `uptime`'s readings and a right answer failed on a runner that was starting up.
  #
  # Each end is widened by the one printed unit the two sides can disagree by rather than by any distance the host can
  # travel: `/proc/loadavg` and a tool's own formatting print the same fixed-point figure with the last digit a unit
  # apart, an Alpine host answering 0.17 where `uptime` printed 0.16, and one host answered 0.010000000000000009
  # against an answer of 0. That is 0.015, which is also what the comparison allowed before it was bounded, so nothing
  # was loosened to make it race-free. Windows keeps no such figure at all.
  it 'reports the load averages the platform reports' do
    reading = lambda do
      [System::LoadAverage.one_minute, System::LoadAverage.five_minutes, System::LoadAverage.fifteen_minutes]
    end

    if System::OS.unix?
      between_platform_readings(-> { platform_load_averages }, 0.015, &reading).each do |mine, low, high|
        expect(mine).to be_between(low, high)
      end
    else
      expect(reading.call).to eq([nil, nil, nil])
    end
  end

  # The drive list is what a Windows caller joins a path to, and a drive substituted for a directory or mapped to a
  # network share is in it: the volume manager's table lists neither, so a table built from it answered fewer drives
  # than the host has. Both directions are compared, so a missing drive and an invented one both fail here.
  it 'reports the drives Windows lists, substituted and mapped ones among them' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    skip 'only Windows keeps a drive list' unless System::OS.windows?

    ours = System::Filesystem.mounts.map { |mount| named(strip_root(mount.path)) }
    theirs = platform_mount_points.map { |point| named(strip_root(point)) }

    expect(ours - theirs).to be_empty
    expect(theirs - ours).to be_empty
  end

  # `findmnt` and `mount` list every filesystem the kernel has, including the ones `df` leaves out, so the check is
  # that nothing this library reports is invented.
  it 'reports a mount point for every mount the platform lists' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    ours = System::Filesystem.mounts.map { |mount| named(strip_root(mount.path)) }
    theirs = platform_mount_points.map { |point| named(strip_root(point)) }

    expect(ours).to include('') if System::OS.unix?
    expect(ours - theirs).to be_empty
  end

  # The device is the first column of every row of the table this library reads, and only the mount point was held: a
  # row whose device was its own mount point passed every runner. The column is compared with the one the kernel's own
  # table holds for that point, which is the column `df` states, so a parse that took the point for the device shows.
  it 'reports the device the kernel names for each mount point it lists' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    skip 'Windows keeps no mount table' if System::OS.windows?

    ours = System::Filesystem.mounts.to_h { |mount| [named(strip_root(mount.path)), named(mount.device)] }

    expect(agreed_table(ours, platform_mount_devices, 'device')).to be_empty
  end

  # A filesystem's size is fixed at the moment it is mounted, unless the mount is a dataset of a pool: `statvfs(3)`'s
  # `f_blocks` is then that dataset's own used space plus what the pool has free, so a write anywhere in the pool moves
  # it. One such box states the figure `findmnt` prints as exactly `blocks * bsize` for each of the pool's datasets, and
  # moved both by the same six 128 KiB blocks when the pool's free moved, so a mount whose own figure differs between
  # two readings is not the fact this example tests: the table is read on either side of this library's answer and only
  # the mounts that state the same figure in both readings are compared.
  #
  # `df` states a whole number of 1024-byte blocks and rounds the count up, which the kernel's own figure need not be a
  # multiple of: one runner's `/boot/efi` states 109,395,456 bytes, which `df` answered as 106,832 blocks, 109,395,968.
  # So the comparison allows the one block that printing rounds away, and a figure in KiB rather than bytes, or a block
  # count taken for bytes, is a factor of 1024 out of the bound. It is read through `findmnt`, which states
  # `/proc/self/mountinfo` rather than the `df` table this library parses.
  it 'reports the size the kernel states for each mount, in bytes' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    skip 'only Linux states a mount size outside df' unless System::OS.linux?

    before = platform_mount_sizes
    skip 'this host has no findmnt' if before.empty?

    ours = System::Filesystem.mounts.to_h { |mount| [named(strip_root(mount.path)), mount.size_bytes] }
    after = platform_mount_sizes

    expect(agreed_table_between_readings(ours, before, after, 'size', :slack => 1024)).to be_empty
  end

  # A Mac states the same figure in 512-byte blocks, which is the multiply a parse can get wrong: the library asks `df`
  # for 1024-byte blocks, and a reader that took the count for bytes, or multiplied by the wrong one of the two, is a
  # factor out of the bound. Each side rounds up to its own unit, so the two figures are at most the larger unit apart
  # and the comparison allows exactly that, as the Linux one allows its block.
  it 'reports the size macOS states for each mount, in bytes' do
    skip 'only a Mac states its table in 512-byte blocks' unless System::OS.osx?

    theirs = mac_mount_sizes
    skip 'this host states no mount size' if theirs.empty?

    ours = System::Filesystem.mounts.to_h { |mount| [named(strip_root(mount.path)), mount.size_bytes] }

    expect(agreed_table(ours, theirs, 'size', :slack => 1024)).to be_empty
  end

  # Free space moves as any process writes, so a mount whose figure differs between the two readings is one that moved
  # while this library was asked, and it is left out rather than held to either statement, as the size example leaves
  # out a pool's datasets. Each platform's own tool is read on either side of this library's answer: `findmnt` states
  # the space available in bytes on Linux, a Mac's `df -P` states it in 512-byte blocks, and Windows states a volume's
  # `SizeRemaining` for the drives that hold one.
  it 'reports the space available on each mount, within the readings that bound it' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    if System::OS.windows?
      before = platform_drive_available
      skip 'this host states no available space' if before.empty?

      ours = System::Filesystem.mounts.to_h { |mount| [named(mount.device), mount.available_bytes] }
      after = platform_drive_available

      # A Windows host states two drives at most, where a UNIX lists a dozen mounts, and one of the two is the
      # runner's own temporary volume, which moves throughout a run. A drive whose two readings differ is left out
      # as the size example leaves out a pool's dataset, and the one that held still is the drive compared; a host
      # whose every drive moved has nothing this example can speak about, and says so rather than passing on no row.
      at_rest = (before.keys & after.keys).select { |device| before[device] == after[device] }
      skip 'the free space on every drive moved between the two readings' if at_rest.empty?

      expect(agreed_table(ours, after.slice(*at_rest), 'available')).to be_empty
    elsif System::OS.linux?
      before = platform_mount_available
      skip 'this host has no findmnt' if before.empty?

      ours = System::Filesystem.mounts.to_h { |mount| [named(strip_root(mount.path)), mount.available_bytes] }
      after = platform_mount_available

      expect(agreed_table_between_readings(ours, before, after, 'available', :slack => 1024)).to be_empty
    elsif System::OS.osx?
      before = mac_mount_available
      skip 'this host states no available space' if before.empty?

      ours = System::Filesystem.mounts.to_h { |mount| [named(strip_root(mount.path)), mount.available_bytes] }
      after = mac_mount_available

      expect(agreed_table_between_readings(ours, before, after, 'available', :slack => 1024)).to be_empty
    else
      skip 'only Linux, macOS and Windows state the space available on a mount'
    end
  end

  # A caller asking about one path gets the row the platform states for that path, read on either side of this
  # library's answer: free space moves while any process writes, so the figure is held between the two readings with
  # the one 1024-byte block a table rounds away, while the mount point and device are the same on both sides.
  it 'reports the space available where a path lives, within the readings that bound it' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    before = platform_path_usage(Dir.pwd)
    skip 'this host states no row for a path' if before.nil?

    ours = System::Filesystem.usage(Dir.pwd)
    after = platform_path_usage(Dir.pwd)

    expect(ours).to be_a(System::Filesystem::Mount)
    expect(ours.path).to eq(before[:path])
    expect(ours.device).to eq(before[:device])
    expect(ours.path).to eq(after[:path])
    expect(ours.device).to eq(after[:device])
    expect(ours.size_bytes).to be_within(1024).of(before[:size_bytes])
    expect(ours.size_bytes).to be_within(1024).of(after[:size_bytes])
    low, high = [before[:available_bytes], after[:available_bytes]].minmax
    expect(ours.available_bytes).to be_between(low - 1024, high + 1024)
  end

  # Windows states a volume's size in the class its drive list comes from, and the reader answers the size the volume
  # behind the letter states, so the two are the same figure through two interfaces. A drive with no volume states no
  # size on either side and is compared nowhere, which is what the drive example above already holds.
  it 'reports the size Windows states for each drive that holds a volume' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?
    skip 'only Windows names a volume by drive letter' unless System::OS.windows?

    theirs = platform_drive_sizes
    skip 'this host states no volume size' if theirs.empty?

    ours = System::Filesystem.mounts.to_h { |mount| [named(mount.device), mount.size_bytes] }

    expect(agreed_table(ours, theirs, 'size')).to be_empty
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

  # The two oracles that read a tool's printed figure, fed the shapes a host whose tools are BusyBox printed on 20 Dec:
  # a `free` that takes no `-b` and states its table in kB, and an `uptime` that takes no `-s` and prints its ordinary
  # line. Both are the fault itself rather than a stand-in for it, and both went red against a library that was right.
  describe 'a tool that states a different unit or shape' do
    # What BusyBox states here: the figure the library agrees with `/proc/meminfo` about, in kB.
    def busybox_free(available: true)
      header = '      total        used        free      shared  buff/cache'
      header += '   available' if available

      "#{header}\nMem:       47728657    12345678     9876543      123456     9876543    47728657\n"
    end

    # BusyBox's answer to a `-s` it does not take: its ordinary line, whose leading clock is the time of day.
    def busybox_uptime
      ' 22:31:04 up 32 days,  3:11,  1 user,  load average: 0.00, 0.01, 0.05'
    end

    # The same host's figure is 47,728,657 KiB, which `/proc/meminfo` states and the library answers as bytes.
    it 'reads a memory figure at the unit the tool states rather than the one it was asked for' do
      expect(free_bytes(busybox_free)).to eq(47_728_657 * 1024)
      expect(free_bytes(busybox_free, :last => true)).to eq(47_728_657 * 1024)
    end

    # A table whose last column is the cache states no available figure, and reading its last field as one would compare
    # the cache with the memory left.
    it 'refuses an available figure a table with no available column does not state' do
      expect(free_states_available?(busybox_free)).to be(true)
      expect(free_states_available?(busybox_free(:available => false))).to be(false)
    end

    it 'reads a boot time only from a date, and states none where the tool printed its ordinary line' do
      booted = Time.parse('2026-12-20 10:00:00').to_i

      expect(uptime_from_boot_time(busybox_uptime)).to be_nil
      expect(uptime_from_boot_time('2026-12-20 10:00:00')).to be_within(2).of(Time.now.to_i - booted)
    end
  end
end
