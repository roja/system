# Changelog

Every release of this gem, newest first, with what a caller has to change. This file is the record a release check
reads: its newest heading has to be the version in `lib/system/version.rb`, and every `@since` and `@deprecated` tag in
the library has to name a version with an entry here.

## [2.1.0] - 2026-12-23

Additions only: every call the release before this one answers keeps its answer.

### Added

- **`System::CPU.physical`** answers the number of physical cores installed, counted once each across sockets and
  hardware threads, where `System::CPU.count` answers every logical CPU. Thread-pool sizing and benchmark code often
  wants the core count, and a Linux `core id` is unique only within its socket, so the answer counts distinct
  `(physical id, core id)` pairs in the `/proc/cpuinfo` the count and the core list already read, falling back to
  each CPU's sysfs topology where the kernel writes neither field and to `nil` where no source states the number.
  macOS answers `hw.physicalcpu`, FreeBSD `kern.smp.cores` and Windows the sum of each socket's `NumberOfCores`. The
  answer is nil rather than raised where the platform states none, and is kept because cores do not change while a
  process runs. `System::CPU.count`, `usable` and `cores` keep their answers.
- **`System::CPU.quota` and `System::CPU.available`** answer the CPU time a cgroup allows this process and the number of
  workers to size a pool from. A container started with `--cpus=1.5` states a quota rather than a set of CPUs, and
  `quota` answers it as a Float (1.5 there, and nil where no quota is set or the host is not Linux), while `available`
  answers the quota rounded up, never above `System::CPU.usable` and never below 1, or `usable` where there is no quota.
  Both are read on every call, because a limit can be changed while a process runs. `System::CPU.count` and
  `System::CPU.usable` keep their answers.
- **`System::CPU.architecture`** answers the machine's architecture as one Symbol, so a build that picks binaries by
  architecture does not have to fold the spellings its platform uses by hand: `x86_64`, `amd64`, `x64` and Windows'
  code 9 answer `:x86_64`, `aarch64`, `arm64` and code 12 answer `:arm64`, the 32-bit x86 and ARM families answer
  `:x86` and `:arm`, and a machine with no shorter name answers its own lower case, so `riscv64` answers `:riscv64`. A
  host that states nothing answers `nil`. This is the machine rather than the interpreter: `RbConfig` names what Ruby
  was built for, so an x86_64 Ruby under Rosetta on an Apple silicon Mac reads `:x86_64` there, where this answers
  `:arm64`. macOS states the hardware through `hw.optional.arm64` and Windows states it as a processor's `Architecture`
  code, because an x64 process emulated on Windows on Arm is told `AMD64` by `PROCESSOR_ARCHITECTURE`. The answer is
  kept, because the machine does not change while a process runs, and reading it builds no core list and reads no
  `/proc/cpuinfo`.
- **`System::CPU.translated?`** answers whether this process runs under the platform's translation of another
  architecture: `true` for an x86_64 Ruby under Rosetta 2 on an Apple silicon Mac or an x64 Ruby on Windows on Arm,
  `false` where the process runs natively, and `nil` where the platform states nothing this library can read. macOS
  states it through `sysctl.proc_translated`, and a child started by a translated process is translated too, so the
  answer is the process's. Windows answers true where `System::CPU.architecture` is `:arm64` and Ruby was built for x86
  or x64, which is what an emulated interpreter there is. Linux and the BSDs answer nil rather than false, because
  user-mode emulation reports the emulated machine to `uname` and nothing states the translation. The answer is kept,
  because a process does not start or stop being translated while it runs. `System::CPU.architecture` keeps its answer.
- **`System::OS.distribution`, `System::OS.distribution_like` and `System::OS.like?`** name the distribution a Linux
  host runs and the families it follows, from the `os-release` file every distribution keeps: `:ubuntu` on Ubuntu and
  `[:debian]` for the family it names, `:rocky` on Rocky Linux with `[:rhel, :centos, :fedora]`, `:freebsd` on FreeBSD
  13 and later. The `ID` is passed through rather than mapped through a table, so a distribution this library has never
  heard of, such as `:nixos`, is still answered, and a file that states no `ID` answers `nil` rather than the
  specification's suggested default of `linux`. The file is `/etc/os-release`, or `/usr/lib/os-release` only where the
  first does not exist, and the two are never merged. The file does not change while a process runs, so it is read once
  and kept. macOS and Windows keep no such file and answer `nil`, `[]` and `false`.
- **`System::OS.version`** answers the operating system's product version as the platform states it, as a String:
  `"24.04"` on Ubuntu, `"3.21.0"` on Alpine and `"14.2"` on FreeBSD from the `VERSION_ID` of the os-release file,
  `"15.2"` on macOS from `sw_vers` and `"10.0.26100"` on Windows from the operating system class. It is the version
  people name a release by rather than the kernel's release, which `Etc.uname[:release]` still states. The answer is
  the platform's string with its whitespace trimmed and nothing else changed, because version schemes differ; a rolling
  distribution that states no `VERSION_ID`, and a platform with no source, answer `nil`. It is kept, because a version
  changes only with an upgrade or a reboot.
- **`System::Filesystem.usage`** answers the mount that holds one path, with the space still available there, so a
  deploy or a backup can ask "is there room here?" before it writes rather than reading the whole table and finding
  the row itself. It answers the same `System::Filesystem::Mount` that `mounts` does, read from the platform's own
  answer for that path: `df -kP` with the expanded path on a UNIX host, and the row of the path's drive letter from
  the drive list on Windows, where a UNC path has no drive letter and answers `nil`. A path that does not exist raises
  `Errno::ENOENT` before a child starts, and a host that cannot state the row answers `nil`. It is read on every call,
  because free space moves.
- **`System::Filesystem::Mount#available_bytes`** answers the space an unprivileged process may still write on a
  mount, in bytes, so a deploy, a cache or a backup can check room before it writes. It is `df`'s `Available` column
  and not its free count, because most filesystems keep a reserve for root, and Windows states it as the volume's
  `SizeRemaining`. A mount that states nothing answers `nil`, as it does for its size.

## [2.0.0] - 2026-12-10

Two changes. This release removes the calls 1.0.0 kept for a program written against 0.1.3, so a program on 1.0.0
moves by replacing the calls below, and one still on 0.1.3 moves the same way and in one step, because nothing between
0.1.3 and this release was published to move through. It also stops `System::Environment.path` raising in a process
that holds no environment at all: that reader answers `nil` there, which is the answer it documents, and `exist?`,
`path?` and `executable_exists?` already answered as though nothing were set.

### Added

- **`System::CPU.cores`** lists the cores this host states, one `System::CPU::Core` each. A core answers its `index`,
  and on Linux the `physical_id` and `core_id` the kernel numbers it by, and its live `mhz`. Windows states no list but
  names each processor in its `Processor Information` counter set, so a core there answers its position in that order
  and the speed its processor states, which is a reading rather than a rating. macOS states counts and per-socket facts
  and no per-core figure, so a core there answers its position, and `mhz` is `nil` there rather than a package figure
  divided by the cores. No core answers a cache, because a cache is shared hardware and its group is a set of CPUs
  rather than a core or a package: on one 24-core socket the kernel lists 24 caches each at levels 1 and 2, shared by
  the two threads of a core, and 8 caches of 8 MB at level 3, shared by three cores apiece, while `lscpu -C` reports
  64 MB for that socket's L3 in total. macOS and Windows state a size per machine or per socket and no sharing set. So
  a cache belongs on an object of its own, which names the CPUs that share it where the platform states them; on a
  core it would be an answer about other cores as well. The list is built from what the host has already stated, so
  a caller pays one read of `/proc/cpuinfo` on Linux and one pass of the counter set on Windows. A counter set naming
  a different number of processors from the count raises `System::CPU::MismatchedCores` rather than putting a reading
  on a core it does not belong to, and `count` and `usable` still build no list.
- **`System::Environment.language`** answers the language the process's locale names, as an ISO 639-1 code. A POSIX
  locale name is `language[_territory][.codeset][@modifier]`, so the leading component is the language and the rest
  says nothing about it: `de_DE.UTF-8` answers `:de` and `pt_BR` answers `:pt`. The variables are read in the order
  POSIX gives them, `LC_ALL` then `LC_MESSAGES` then `LANG`, and one held empty is read past. `C` and `POSIX` name a
  locale and no language, and so does a component outside the standard's two-letter set, so each answers `nil` rather
  than the nearest code the library carries. A process with no environment at all answers `nil`, as every other reader
  in this module does. The method takes no arguments: 0.1.0 documented `OS.language` with `:iso_639` and flags for the
  territory and the codeset, and a territory is not the language's fact.

### Fixed

- **The readers that raised on an embedded build.** `System::Memory.total_bytes`, `System::Memory.available_bytes` and
  the three `System::LoadAverage` averages answered `TypeError` and `ArgumentError` there, because `Integer()` and
  `Float()` take one argument in that interpreter and this library passed them two. Each answers a figure or nil where
  the host states nothing, which is what it documents. `System::Environment.exist?` answered `false` on a build whose
  own `ENV` held a search path, and `path`, `path?`, `variable` and `executable_exists?` answered nothing behind it:
  `exist?` tells the truth there now, and `executable_exists?` stops naming a command missing from a path it is on.
- **The search path on an embedded build.** `System::Environment.executable_exists?` answered `nil` for every name
  there, because that interpreter carries no `File.executable?` and nothing in the library could tell a program from a
  file that is only readable. The shell such a host starts its children through is the one thing there that knows what a
  search path holds, so a name with no separator now answers true or false through one child, which walks the path
  inside that shell and answers the first entry holding a file this process may run. The shell's own search is not
  asked for it: `command -v` names a builtin, which a shell runs with no file on the path at all, so `cd` answered true
  where a full interpreter answers false, and `echo` and `test` answered the builtin's name where the walk finds the
  file beside them. A name holding a separator is the file the caller named rather than a name to search for: it is
  still the file this interpreter tests, and the answer is `nil` where it cannot test one, rather than one child started
  for every directory of a search path the name was never on. On a full interpreter the answer is unchanged, and no
  child is started for it.
- **The mount table on an embedded build.** `System::Filesystem.mounts` raised `NoMethodError` there, because the
  child it reads a table through was started with `Process.spawn`, and that interpreter has `IO.popen` instead. The two
  starts answer the same output: where one runs the program itself, the other runs it through the shell, with every
  argument quoted and the error stream folded into the one stream it can read. A tool that overruns its deadline is
  refused there too, and the refusal says the tool is left to end on its own, since that interpreter keeps no
  `Process.kill`.

### Removed

The 0.1.0 calls, removed as 1.0.0 said they would be. Each is one line to replace.

- **`System.os`**: ask `System::OS.name`.
- **`System.operating_system`**: ask `System::OS.name`.
- **`System.java?`**: ask `System::Ruby.java?`.
- **`System.jruby?`**: ask `System::Ruby.jruby?`.
- **`HostSystem`**: name `System`, which is what the constant was an alias of.

## [1.0.0] - 2026-12-06

The first supported release since 0.1.3, which came out in 2012. It keeps every 0.1.3 call working, with the
exceptions below written out, and adds the modules the 0.1.3 README promised but never implemented.

### Answers that changed

Every answer a 0.1.3 caller holds differently, each with what to change. A call that still answers what it answered is
not here.

- **`System::OS.name` on `dragonfly`**: `:unknown` in 0.1.3, `:bsd` now, which is the name every BSD answers. A `case`
  that reached its `:unknown` branch now reaches `:bsd`; ask `System::OS.dragonfly?` for the flavour.
- **`System::OS.name` on `sunos`**: `:unknown` in 0.1.3, `:solaris` now, the family a SunOS host belongs to.
- **`System::OS.name` on `aix`**: `:unknown` in 0.1.3, `:aix` now. AIX, IRIX and HP-UX answer names outside the seven
  constants, so a `case` over those constants needs a branch for one, or a fallback that answers it.
- **`System::OS.name` on `irix`**: `:unknown` in 0.1.3, `:irix` now.
- **`System::OS.name` on `hpux`**: `:unknown` in 0.1.3, `:hpux` now.
- **`System::OS.name` on `mingw`**: `:unknown` in 0.1.3, `:windows` now. Ruby names its own Windows build `mingw32` or
  `x64-mingw-ucrt`, and neither holds the `win` 0.1.3 looked for, so it named every such host unknown.
- **`System::Ruby.name` on `mswin`**: `nil` in 0.1.3, `:mri` now, and the same holds on Cygwin, because 0.1.3's
  answer for MRI excluded those two hosts. RubyInstaller, which is the usual Windows Ruby, answered `:mri` there
  already and still does: its `host_os` is `mingw32` or `x64-mingw-ucrt`, which 0.1.3 never matched.
- **`System::Ruby.name` on `truffleruby`**: `:mri` in 0.1.3, `:truffleruby` now, which is the name the interpreter
  reports for itself. A caller that treated `:mri` as "not a JVM" should compare `System::Ruby.name` with the name it
  means.
- **`System::Ruby.language` on `truffleruby`**: `:c` in 0.1.3, `nil` now: the interpreter reports a language that is
  not one of the ones `System::Ruby::LANGUAGES` lists, and a fact the gem cannot name is answered as unknown.
- **`System::Ruby.ruby?` on `truffleruby`**: `true` in 0.1.3, `false` now, for the same reason. Ask
  `System::Ruby.name` when what you mean is "which interpreter", and `System::Ruby.jruby?` when you mean the JVM.
- **`System::Ruby.jruby?` on JRuby**: `0` in 0.1.3, `true` now, and `System.jruby?` answers the same through its
  warning, because the value is the answer now, where 0.1.3 had the position a pattern matched at. Both read as true
  in a condition, so a branch is unaffected and a comparison against `0` is not. Ask `System::Ruby.name` for which
  interpreter it is.

- **`System::VERSION` is a `String`**: a `Version` object in 0.1.3, from the `version` gem, so `System::VERSION.major`
  answered `"0"` and `bump!` worked. The constant is `"1.0.0"` now, because the gem carries no runtime dependency, and
  a `String` has no `major`. Compare it as a string, or wrap it: `Gem::Version.new(System::VERSION)`.

### Changed, and what to change in your code

- **Ruby 3.1 or later.** 0.1.3 declared no floor and ran on 1.8. Nothing to do on a supported Ruby; RubyGems keeps
  serving 0.1.3 to any resolver still on an older one.
- **No runtime dependencies.** 0.1.3 required the `version` gem for `System::VERSION`; that constant is now written in
  `lib/system/version.rb`. Nothing to do, and `version` can leave a lockfile that carried it only for this gem.
- **`require "system"` loads this library and nothing else, and leaves your `$LOAD_PATH` alone.** 0.1.3 ran
  `require 'bundler/setup'`, so a gem-installed copy raised `LoadError` inside any application that was not a Bundler
  one, and it unshifted its own `lib` onto `$LOAD_PATH`. Nothing to do, and no load order to arrange.
- **`System::CPU.count` raises `System::CPU::UnknownCount` where 0.1.3 returned `1`.** The gem answers a platform fact
  it can establish or says it cannot; a guessed `1` was wrong on every host with more than one CPU. It answers from
  memory after the first call. Rescue the error if you need a fallback, or call `System::CPU.usable` for the count this
  process may use.
- **`System::CPU.count` reads the CPUs installed, from another source where 0.1.3 read something else.** On a JVM 0.1.3
  answered `Runtime.availableProcessors`, which is what the process may use rather than what is installed; that number
  is now `System::CPU.usable`. On Windows it asked `Win32_ComputerSystem` for its `NumberOfProcessors`, which counts the
  sockets, and the count now comes from `NUMBER_OF_PROCESSORS`, which counts the CPUs and their cores. On a host where
  `availableProcessors` was the answer you wanted, ask `System::CPU.usable`.
- **`System::CPU.count` on Linux answers the CPUs a kernel lists without naming them.** Where `/proc/cpuinfo` carries
  no `processor` lines, which some arm64 kernels do, 0.1.3 counted none of them and answered `0` for a host that has
  them. The count now falls back to `/sys/devices/system/cpu/present`, which those kernels still write.
- **The 0.1.0 calls warn once per process.** `System.os`, `System.operating_system`, `System.java?` and
  `System.jruby?` answer what they answered and say, once, which call replaces them, under `-W:deprecated` or
  `Warning[:deprecated]`. Silence them by calling `System::OS.name`, `System::Ruby.java?` and `System::Ruby.jruby?`. A
  test suite that treats a warning as a failure sees one wherever the old call is made, once.
- **`System::OS.flavour` is where a family's specific system is named.** `System::OS.name` folds a family to 0.1.3's
  name (`:bsd` on FreeBSD, OpenBSD and NetBSD, `:windows` on Cygwin), so `os.name` and the predicates keep their
  0.1.3 answers; `System::OS.flavour` answers `:freebsd`, `:openbsd`, `:netbsd`, `:cygwin`.

### The 0.1.3 surface, and which calls speak up

All 46 calls and constants the recorded surface of the published 0.1.3 lists are here: the four `System` calls,
`System::OS.name` with its six predicates, `System::CPU.count`, the 23 `System::Ruby` calls, and the `System` and
`System::OS` constants. `HostSystem`, which that gem also defined, is an alias for `System`. Nothing was removed, so
nothing needs a shim, and the suite answers the recorded surface, so a call that goes missing fails here rather than in
a caller's application.

Four of the 46 speak up, once per process, under `-W:deprecated` or `Warning[:deprecated]`, because a rename is worth
one line rather than a silent change. Each answers what it always answered:

| Call | Answers | Replaced by |
| --- | --- | --- |
| `System.os` | the OS name | `System::OS.name` |
| `System.operating_system` | the OS name | `System::OS.name` |
| `System.java?` | whether the interpreter is a JVM | `System::Ruby.java?` |
| `System.jruby?` | whether the interpreter is JRuby | `System::Ruby.jruby?` |

The other 42 surface entries say nothing, `HostSystem` among them: an alias cannot speak up without speaking on every load
of the library.

### Added

- `System::CPU.usable`, the CPUs this process may use, which is fewer than `count` under `taskset`, a container's
  cpuset or a JVM limit, and is read on every call because a running process can be moved.
- `System::Memory.total_bytes` and `System::Memory.available_bytes`, answering a container's own limit where one is set
  below the host's total.
- `System::Uptime.seconds`, `System::LoadAverage.one_minute`, `five_minutes` and `fifteen_minutes`, and
  `System::Filesystem.mounts`.
- `System::Environment.exist?`, `path`, `path?` and `executable_exists?`, with `System::Env` as a short alias.
- `System::Dimensions`, a width and a height with `to_a`, `to_h` and `to_s`.
- `System::OS.current`, the type of the host within its family, and `System::OS::Types`, a hierarchy
  (`Types::FreeBSD < Types::BSD < Types::UNIX`) whose classes compare equal to the Symbol of their own flavour.
- One predicate for each system the gem names: `linux?`, `windows?`, `solaris?`, `osx?`, `darwin?`, `bsd?`,
  `freebsd?`, `openbsd?`, `netbsd?`, `dragonfly?`, `cygwin?`, `aix?`, `irix?`, `hpux?`, `unix?` and `unknown?`. All but
  the six 0.1.3 had are new, so a caller whose `System::OS.unix?` raised `NoMethodError` has an answer now.
- `System::OS.detect`, which names the operating system a given platform string describes, and `System::OS.list`, the
  types the gem knows. Both are what the suite drives the detection ladder with.
- `System::Helpers::Child::TimedOut`, raised when a tool a module runs overruns the deadline it was given, naming the
  tool, rather than a call waiting on a wedged `df` or management repository for as long as that host takes to answer.

### Fixed

- A comma-decimal locale no longer turns `LoadAverage` into nonsense: every numeric child process runs under
  `LC_ALL=C`, so macOS answering `{ 2,97 2,36 2,10 }` is read as three numbers wherever the suite or the caller runs.
- A mount point outside ASCII no longer raises: the mount table is read as bytes and each name comes back as UTF-8,
  with bytes that are not UTF-8 replaced, so `LANG=C` is no longer a reason for `Filesystem.mounts` to fail.
- A memory-limited container reports its own limit rather than the host's total, from the cgroup v1 and v2 figures,
  and says the number is a floor because the usage figure includes page cache.

## [0.1.3] - 2012-11-20

The last release before 1.0.0, and the one on RubyGems for fourteen years.

- `System::OS.name` and the seven names as Symbols, with `linux?`, `windows?`, `solaris?`, `bsd?`, `osx?` and
  `darwin?`.
- `System::CPU.count`.
- `System::Ruby`: `name`, `language`, `engine_version`, `engine_version?`, `java?`, `ruby?`, `jruby?`.
- The 0.1.0 calls, deprecated: `System.os`, `System.operating_system`, `System.java?`, `System.jruby?`, and
  `HostSystem` as a name for `System`.

## [0.1.1] - 2012-11-10

- `System::OS` and `System::CPU` split out of the single file, with the names and the predicates above.
- `System::Ruby.name` and the interpreter list.

## [0.1.0] - 2010-01-23

- The first release: `System.os`, `System.java?`, `System.jruby?` and `System::CPU.count`.
