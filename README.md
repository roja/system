# System

A library to easily gather information on the current system environment.

## About

System is a cross-platform interface to gather system information from the current host.

System offers a simple to use interface to gather an array of information including; OS, CPU, Filesystem, etc.

## Status

Supported: Ruby 3.1 and later, on Linux, macOS and Windows, on MRI and JRuby.

1.0.0 is the version this tree builds, and the first supported release since 2012. `gem install system` still answers
0.1.3, the 2012 release, until 1.0.0 is pushed to RubyGems; `CHANGELOG.md` lists every change a 0.1.3 caller has to
make, and every answer the two versions give differently.

How fast it is, measured on one 48-core Linux host on Ruby 3.4.13 against the four things you would otherwise ask.
Each row is one `require` and the first answer, then what each answer after that costs:

| For the CPU count | `require` and first answer | each call after |
| --- | --- | --- |
| `System::CPU.count` | 20 ms | 0.10 us |
| `Etc.nprocessors`, the standard library | 1.8 ms | 0.92 us |
| `sys-cpu` | 26 ms | 0.11 us |
| `facter` | 355 ms | 1.5 us |
| `ohai` | 1.8 s | 0.70 us |

Those are medians of several runs on that one shared host, so read them as magnitudes rather than as digits.
`System::CPU.count` answers from memory after its first call, which is what keeps every call after that cheaper than
asking the standard library again; `System::OS.name` costs 19 ms to require and 2.2 us a call, and it reads the
platform every time.

## Quick start

### Install

### Bundler: `gem "system"`

### RubyGems: `gem install system`

## Usage

```ruby
require "system"

System::Ruby.java?  # => Are we running on java?
System::Ruby.jruby? # => Are we running on jruby?
System::OS.name     # => Current OS name as a Symbol i.e. :windows, :linux, :osx, :bsd, :darwin, :solaris
System::OS.linux?   # => Is the host's OS named Linux? Also windows?, solaris?, bsd?, osx? and darwin?
System::OS.unix?    # => Is the host's OS derived from UNIX?
System::CPU.count   # => Number of CPUs installed, including individual cores
System::CPU.usable  # => Number this process may use, which is fewer where it was pinned to a subset

System::Memory.total_bytes     # => Installed memory, in bytes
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
JVM limit pinned it, and is read on every call because a running process can be moved between CPUs. Where no path on a
host can answer, the count raises `System::CPU::UnknownCount` naming everything it tried, rather than returning a
guess.

`System::Memory` answers a container's own limit where one is set below the host's total, because that limit is what
the process is held to: `/proc/meminfo` states the host's figures even at `--memory=256m`. `System::Filesystem.mounts`
reads the mount table as bytes and answers each name as UTF-8, with the bytes that are not UTF-8 replaced, so a mount
point named in the user's own alphabet is a path like any other under `LANG=C` rather than an `ArgumentError`. On
Windows the volumes are the ones the volume manager lists with a drive letter, which leaves out a drive mapped to a
network share or substituted for a directory; on a UNIX host every entry in the table is answered.

###### Build Status

[![Build Status](https://github.com/roja/system/actions/workflows/ci.yml/badge.svg)](https://github.com/roja/system/actions/workflows/ci.yml)

## Contributing

* Check out the latest master to make sure the feature hasn't been implemented or the bug hasn't been fixed yet
* Check out the issue tracker to make sure someone already hasn't requested it and/or contributed it
* Fork the project
* Start or switch to a testing/unstable/feature/bugfix branch
* Commit and push until you are happy with your contribution
* Make sure to add tests for it. This is important so I don't break it in a future version unintentionally.
* Please try not to mess with the Rakefile or gemspec.

## Licence

### Copyright

Copyright © 2009-2012 Roja Buck and Ryan Scott Lewis

The MIT licence (MIT) - see LICENSE for further details.

<!-- claims:start -->
- **correctness coverage**: not yet measured (aim: it does what the specification defines).
- **throughput**: not yet measured (aim: it handles load on one core).
- **latency**: not yet measured (aim: most requests answer quickly under load).
<!-- claims:end -->
