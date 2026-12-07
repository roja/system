![system](https://raw.githubusercontent.com/roja/system/master/docs/assets/logo.svg#gh-light-mode-only)
![system](https://raw.githubusercontent.com/roja/system/master/docs/assets/logo-dark.svg#gh-dark-mode-only)

# System

System answers what the host is: its operating system, CPU count, memory, the machines it can run on, how long
it has been up, how loaded it is, what is mounted and what is in the environment. Every answer comes from the source the
platform itself keeps, so there is nothing to compile and nothing else to install.

It was first written in 2010 by Roja Buck and Ryan Scott Lewis, as the pure Ruby answer to a question their other gems
each asked in their own way: is this Windows, which UNIX, and how many CPUs may this process use. Its last release,
0.1.3, came in 2012, and the README then promised modules for memory, uptime, load average and mounts the code never
carried. 1.0.0 is the first supported release since: it keeps every 0.1.3 call working, the changes
are in `CHANGELOG.md`, and it builds the promised modules.

## Status

Supported: Ruby 3.1 and later, on Linux, macOS and Windows, on MRI.

1.0.0 is the version this tree builds; `~> 0.1.3` still resolves the 2012 release on RubyGems, and `CHANGELOG.md`
lists every change a 0.1.3 caller has to make.

[![Build Status](https://github.com/roja/system/actions/workflows/ci.yml/badge.svg)](https://github.com/roja/system/actions/workflows/ci.yml)

The CI matrix is 15 cells, three operating systems by five Ruby releases, and each cell asks the platform's own tools
the questions this library answers, so a parser that drifts from its platform fails there.
Beside it: FreeBSD, Ruby head, two locale runs, Alpine, and a container capped at 256 MiB.

How fast it is, on one 48-core Linux host and Ruby 3.4.13, against the four things you would otherwise ask.
Each row is one `require` and the first answer, then what each answer after that costs:

| For the CPU count | `require` and first answer | each call after |
| --- | --- | --- |
| `System::CPU.count` | 26 ms | 0.11 us |
| `Etc.nprocessors`, the standard library | 1.5 ms | 0.95 us |
| `sys-cpu` | 32 ms | 0.15 us |
| `facter` | 357 ms | 1.9 us |
| `ohai` | 2.0 s | 3.9 us |

Medians of several runs on one shared host: read them as magnitudes, not digits.
`System::CPU.count` answers from memory after its first call, which is what keeps every call after that cheaper than
asking the standard library again; `System::OS.name` costs 26 ms to require and 5.3 us a call, and it reads the
platform every time. The gem unpacks to 83 KiB, and its `.gem` is 27 KiB, against 1.8 MiB for `sys-cpu` and `ffi`
together; every figure here is measured in [docs/evidence.md](https://raw.githubusercontent.com/roja/system/master/docs/evidence.md).

<!-- claims:start -->
- **correct on the matrix**: 100 (100 to 100), worst case 100. Every cell of the matrix answers what the platform it ran on answers.
- **cheap calls**: 0.11 (0.077 to 0.147), worst case 0.147. A call costs about a tenth of a microsecond, cheaper than asking the standard library again.
- **light**: 83 (83 to 83), worst case 83. 83 KiB installed, and nothing else to install.
<!-- claims:end -->

## Quick start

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
System::CPU.usable # => the number this process may use
```

## Usage

```ruby
require "system"

System::Ruby.java?  # => Are we running on java?
System::Ruby.jruby? # => Are we running on jruby?
System::OS.name     # => The host's OS name as a Symbol, every name listed above
System::OS.linux?   # => Is the host's OS named Linux? Also windows?, solaris?, bsd?, osx? and darwin?
System::OS.unix?    # => Is the host's OS derived from UNIX?
System::CPU.count   # => Number of CPUs installed, including individual cores
System::CPU.usable  # => Number this process may use, which is fewer where it was pinned to a subset

System::Memory.total_bytes     # => Bytes this process can be given: the host's memory, or a container's limit
System::Memory.available_bytes # => Memory a process can still be given, in bytes, or nil where the host cannot say
System::Uptime.seconds         # => Seconds since this host booted, or nil where no path can answer
System::LoadAverage.one_minute # => Load over the last minute, and five_minutes and fifteen_minutes beside it
System::Filesystem.mounts      # => Each mounted filesystem's device, mount point and size in bytes

System::Environment.exist?("HOME")             # => Is HOME set in this process's environment?
System::Environment.path                       # => The PATH this process was given
System::Environment.executable_exists?("ruby") # => Is ruby on the PATH?
```

The name is a Symbol and each name is a constant, so `System::OS.name == System::OS::OSX` and a `case` statement over
the constants are both tests that hold on a Mac. The system within a family is a class in `System::OS::Types`
(`Types::FreeBSD < Types::BSD < Types::UNIX`), which `System::OS.current` answers and which compares equal to its own
Symbol, so `System::OS.current == System::OS::OSX` holds too. `System::OS.flavour` names what a family folds together:
`:freebsd` on a host named `:bsd`, `:cygwin` on a host named `:windows`.

`System::CPU.count` is the number of CPUs installed, which changes only on CPU hotplug and so is read once.
`System::CPU.usable` is the number this process may use, which is smaller where `taskset`, a container's cpuset or a
JVM limit pinned it, and is read on every call because a running process can be moved between CPUs. It counts CPUs rather than a share of
them, so a cgroup CPU quota is not counted. Where no path on a
host can answer, the count raises `System::CPU::UnknownCount` naming everything it tried, rather than returning a
guess.

`System::Memory` answers a container's own limit where one is set below the host's total, because that limit is what
the process is held to: `/proc/meminfo` states the host's figures even at `--memory=256m`. `System::Filesystem.mounts`
reads the mount table as bytes and answers each name as UTF-8, with the bytes that are not UTF-8 replaced, so a mount
point in the user's own alphabet is a path like any other under `LANG=C`. Every platform tool runs under a deadline, so a call raises `System::Helpers::Child::TimedOut` rather than waiting on
a wedged one.

On
Windows every drive is answered, a mapped or substituted one among them, with the volume's size behind a letter
where there is one; on a UNIX host every entry in the table is answered.

## Working on it

```console
$ bundle install
$ bundle exec rake                      # the style the project holds itself to, then the suite
$ bundle exec rspec                     # the suite alone
$ ruby script/packaging_check.rb        # build the gem, install it in an empty directory, run the example above
$ ruby script/dependents.rb --gems      # the gems that depend on this one, and the projects found calling it
```

JRuby is supported on Linux and macOS, where CI runs it; a JVM on Windows does not pass the suite yet. A change that adds an answer adds the example comparing it with the
platform's own tool in `spec/system/platform_spec.rb`; a parser change adds the fixture a real host printed.

## Licence

Copyright © 2009-2026 Roja Buck and Ryan Scott Lewis. The MIT licence (MIT), see [LICENSE](LICENSE) for the details.
