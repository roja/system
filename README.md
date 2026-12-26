<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/roja/system/main/docs/assets/logo-dark.svg">
    <img src="https://raw.githubusercontent.com/roja/system/main/docs/assets/logo.svg" alt="system" width="360">
  </picture>
</p>
<p align="center">
  <a href="https://github.com/roja/system/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/roja/system/ci.yml?branch=main&style=flat&label=CI" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-blue?style=flat" alt="Licence: MIT"></a>
  <a href="https://rubygems.org/gems/system"><img src="https://img.shields.io/gem/v/system?style=flat&label=gem" alt="Gem version"></a>
</p>

System tells a Ruby program what it's running on: the operating system, how many CPUs it has and how many it may use,
how much memory there is, and how long the machine has been up. It also says how busy it is, what's mounted and what
is in the environment. It asks the platform's own sources for each answer, so there's nothing to compile and nothing else to
install.

Ryan Scott Lewis and I wrote it in 2010, because my research needed a program to know what kind of machine it was on and
how much it could ask of it. It sat quietly for years while people kept finding it, so this release brings it up to date
and finally builds the memory, uptime, load and disk parts the old README promised. Nothing was published between 0.1.3
and this release, so a program still on 0.1.3 moves here in one step, replacing the four calls this release removes,
because each was a second name for a method that already answers.
[The changelog](https://github.com/roja/system/blob/main/CHANGELOG.md) lists what went, and every place an answer
changed.

## Status

Supported: Ruby 3.1 to 4.0, on Linux, macOS and Windows, on MRI.

2.1.0 is the version this tree builds.

Usable. CI checks every answer against the platform's own tools on all three, weekly as well as on every push.

Three jobs may fail without turning the badge red: `Ruby head`, which is not a release this version supports,
`JRuby on Windows`, where the JVM does not pass the suite yet, and `An x64 Ruby on Windows on Arm`, where an emulated
interpreter does not pass it yet either. Every other job must pass.

An interpreter that cannot `require` this library cannot load it at all, which is the one shape of Ruby this release
does not reach.

<!-- claims:start -->
- **the right answer on every supported OS and Ruby**: Every answer matches what the platform's own tools say, on Linux, macOS and Windows, in each of the 15 cells CI runs.
- **cheap enough to call anywhere** (microseconds a call, once required): Quick: once loaded, a call costs well under a microsecond.
- **nothing extra to install** (KiB installed): 156 KiB installed, with nothing else to install.
<!-- claims:end -->

The measurements behind those figures, and what each was compared against, are in
[docs/evidence.md](https://github.com/roja/system/blob/main/docs/evidence.md).

## Quick start

Install it:

```console
$ gem install system
```

With Bundler, add it to the `Gemfile`:

```ruby
gem "system"
```

Then ask it anything:

```ruby
require "system"

System::OS.name    # => :linux, :osx, :windows, :bsd, :solaris, :darwin, :aix, :irix, :hpux or :unknown
System::CPU.count  # => the number of CPUs installed, cores included
System::CPU.physical # => the number of physical cores, counted once each; nil where the platform states none
System::CPU.usable # => the number this process may use
System::CPU.cores  # => one entry per core, each with its index and, where the platform states them, its package,
                   #    physical core and live speed
```

## Usage

```ruby
require "system"

System::Ruby.java?  # => Are we running on java?
System::Ruby.jruby? # => Are we running on jruby?
System::OS.name     # => The host's OS name as a Symbol, every name listed above
System::OS.linux?   # => Is the host's OS named Linux? Also windows?, solaris?, bsd?, osx? and darwin?
System::OS.unix?    # => Is the host's OS derived from UNIX?
System::OS.distribution        # => The distribution os-release names, :ubuntu or :alpine, or nil where none is kept
System::OS.like?(:debian)      # => Does the distribution, or a family it follows, name debian?
System::OS.version             # => The operating system's product version as a String, "24.04" or "15.2", or nil
System::CPU.count        # => Number of CPUs installed, including individual cores
System::CPU.physical     # => Number of physical cores, counted once across sockets and threads, or nil
System::CPU.usable       # => Number this process may use, which is fewer where it was pinned to a subset
System::CPU.quota        # => CPU time a cgroup allows as a Float, 1.5 for a container started with --cpus=1.5, or nil
System::CPU.available    # => Workers to size a pool from: the quota rounded up, kept to the usable count, and at least 1
System::CPU.cores        # => Each core's index and, where the platform states them, its package and live speed
System::CPU.architecture # => The machine's architecture as a Symbol, :x86_64 or :arm64 for most, or nil
System::CPU.translated?  # => Whether this process is emulated, true under Rosetta 2 or on Windows on Arm, or nil

System::Memory.total_bytes     # => Bytes this process can be given: the host's memory, or a container's limit
System::Memory.available_bytes # => Memory a process can still be given, in bytes, or nil where the host cannot say
System::Uptime.seconds         # => Seconds since this host booted, or nil where no path can answer
System::LoadAverage.one_minute # => Load over the last minute, and five_minutes and fifteen_minutes beside it
System::Filesystem.mounts      # => Each filesystem's device, mount point and size in bytes, where the host states one
System::Filesystem.usage(Dir.pwd) # => The mount holding this path, with the space still available there, or nil

System::Environment.exist?("HOME")             # => Is HOME set in this process's environment?
System::Environment.path                       # => The PATH this process was given
System::Environment.executable_exists?("ruby") # => Is ruby on the PATH?
System::Environment.language                   # => The language the locale names, as an ISO 639-1 code, or nil
```

The OS name is a Symbol, so `System::OS.name == System::OS::OSX` and a `case` over the names both work.
`System::CPU.count` is the CPUs installed; `System::CPU.physical` counts cores, not threads, once each across the
sockets a machine has and the hardware threads a core presents, and answers nil where the platform states no core
count. `System::CPU.usable` is how many this process may actually use, which is
fewer under `taskset`, a container or a JVM limit. `System::CPU.cores` lists them one at a time: Linux states each
core's package, physical core and live speed, Windows names each processor in its `Processor Information` counter set
and states its speed there, and macOS states a speed for the package and none for a core, so a core answers what its
platform states and nothing it does not. No core answers a cache, because all three platforms keep one per sharing
group or per socket rather than per core. `System::CPU.quota` is the CPU time a cgroup allows, as a
share of one CPU, so a container started with `--cpus=1.5` answers 1.5 and a host that states no quota answers nil; it is
read on every call because a limit can change while a process runs. `System::CPU.available` is the figure to size a
thread pool from: the quota rounded up, never above the usable count and never below one, and the usable count where no
quota is set. `System::CPU.architecture` is the machine's architecture, not the one Ruby
was built for, so an x86_64 Ruby under Rosetta on an Apple silicon Mac answers `:arm64`, which is the hardware its
binaries run on. `System::OS.distribution` comes from the host's `os-release` file, the one Linux distributions keep
and FreeBSD has kept since 13, and the ID it states is passed through rather than mapped, so a distribution this
library has never heard of is still answered. `System::OS.version` is the operating system's product version as a
String, the one people name a release by, rather than the kernel's release. Each mount also answers
`available_bytes`, the space an unprivileged process may still write there. `System::Filesystem.usage` answers the one
mount holding a path, for a caller deciding whether a write fits there: it starts a child on every call on a UNIX host
and runs a PowerShell query on Windows, because free space moves.
Memory answers a container's own limit
where there is one,
because that's what the process is held to. A language is the environment's fact rather than the host's, so
`System::Environment.language` reads the locale the process was started in, and answers nil rather than a guess
where that locale names no language. If a platform tool hangs, the call gives up after a deadline and says so,
instead of waiting forever.

## Working on it

```console
$ bundle install
$ bundle exec rake                      # the style the project holds itself to, then the suite
$ bundle exec rspec                     # the suite alone
$ ruby script/packaging_check.rb        # build the gem, install it in an empty directory, run the example above
$ ruby script/dependents.rb             # the gems that depend on this one, and the projects found calling it
$ gh run view <id> --json conclusion,jobs | ruby script/allowed_failures.rb  # name a job that failed in a green run
```

JRuby runs in CI on Linux and macOS; it doesn't pass on Windows yet. If you add an answer, add the example in
`spec/system/platform_spec.rb` that checks it against the platform's own tool.

## Licence

Copyright © 2009-2026 Roja Buck and Ryan Scott Lewis. The MIT licence, see [LICENSE](LICENSE) for the details.
