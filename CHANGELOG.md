# Changelog

Every release of this gem, newest first, with what a caller has to change. This file is the record a release check
reads: its newest heading has to be the version in `lib/system/version.rb`, and every `@since` and `@deprecated` tag in
the library has to name a version with an entry here.

## [1.0.0] - 2026-12-06

The first supported release since 0.1.3, which came out in 2012. It keeps every 0.1.3 call working, with the
exceptions below written out, and adds the modules the 0.1.3 README promised but never implemented.

### Changed, and what to change in your code

- **Ruby 3.1 or later.** 0.1.3 declared no floor and ran on 1.8. Nothing to do on a supported Ruby; RubyGems keeps
  serving 0.1.3 to any resolver still on an older one.
- **No runtime dependencies.** 0.1.3 required the `version` gem for `System::VERSION`; that constant is now written in
  `lib/system/version.rb`. Nothing to do, and `version` can leave a lockfile that carried it only for this gem.
- **`System::CPU.count` raises `System::CPU::UnknownCount` where 0.1.3 returned `1`.** The gem answers a platform fact
  it can establish or says it cannot; a guessed `1` was wrong on every host with more than one CPU. It still counts
  the CPUs installed, as 0.1.3 did, and answers from memory after the first call. Rescue the error if you need a
  fallback, or call `System::CPU.usable` for the count this process may use.
- **`System::OS.unix?` answers `false` on Windows**, where 0.1.3 answered `nil`. A predicate returning `nil` makes
  `if` and `unless` disagree about what it means. 0.1.3's documented comparisons are unchanged: the seven names are
  still Symbols, `System::OS.name == System::OS::OSX` still holds, and a `case` over the constants still matches.
- **`System::OS.flavour` is where a family's specific system is named.** `System::OS.name` folds a family to 0.1.3's
  name (`:bsd` on FreeBSD, OpenBSD and NetBSD, `:windows` on Cygwin), so `os.name` and the predicates keep their
  0.1.3 answers; `System::OS.flavour` answers `:freebsd`, `:openbsd`, `:netbsd`, `:cygwin`. A MinGW host that 0.1.3
  called `:unknown` is now `:windows`.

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
- `System::Ruby.engine_version` and `engine_version?` as first-class methods, and `System::Ruby.engine`, `version`,
  `patchlevel`, `platform`, `revision`, `release_date`, `copyright`, `description` with `?` forms beside each.
- One predicate for each system the gem names: `linux?`, `windows?`, `solaris?`, `osx?`, `darwin?`, `bsd?`,
  `freebsd?`, `openbsd?`, `netbsd?`, `dragonfly?`, `cygwin?`, `aix?`, `irix?`, `hpux?`, `unix?` and `unknown?`.
- `System::OS.detect`, which names the operating system a given platform string describes, and `System::OS.list`, the
  types the gem knows. Both are what the suite drives the detection ladder with.

### Fixed

- A comma-decimal locale no longer turns `LoadAverage` into nonsense: every numeric child process runs under
  `LC_ALL=C`, so macOS answering `{ 2,97 2,36 2,10 }` is read as three numbers wherever the suite or the caller runs.
- A mount point outside ASCII no longer raises: the mount table is read as bytes and each name comes back as UTF-8,
  with bytes that are not UTF-8 replaced, so `LANG=C` is no longer a reason for `Filesystem.mounts` to fail.
- A memory-limited container reports its own limit rather than the host's total, from the cgroup v1 and v2 figures,
  and says the number is a floor because the usage figure includes page cache.

## [0.1.3] - 2012-11-20

The last release before 1.0.0, and the one on RubyGems for fourteen years.

- `System::OS.name` and the seven names as Symbols, with `linux?`, `windows?`, `solaris?`, `bsd?`, `osx?`, `darwin?`
  and `unix?`.
- `System::CPU.count`.
- `System::Ruby`: `name`, `language`, `engine_version`, `engine_version?`, `java?`, `ruby?`, `jruby?`.
- The 0.1.0 calls, deprecated: `System.os`, `System.operating_system`, `System.java?`, `System.jruby?`, and
  `HostSystem` as a name for `System`.

## [0.1.1] - 2012-11-10

- `System::OS` and `System::CPU` split out of the single file, with the names and the predicates above.
- `System::Ruby.name` and the interpreter list.

## [0.1.0] - 2010-01-23

- The first release: `System.os`, `System.java?`, `System.jruby?` and `System::CPU.count`.
