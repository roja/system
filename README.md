<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/logo-dark.svg">
    <img src="docs/assets/logo.svg" alt="system" width="360">
  </picture>
</p>
<p align="center">
  <a href="https://github.com/roja/system/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/roja/system/ci.yml?branch=master&style=flat&label=CI" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-blue?style=flat" alt="Licence: MIT"></a>
  <a href="https://rubygems.org/gems/system"><img src="https://img.shields.io/gem/v/system?style=flat&label=gem" alt="Gem version"></a>
</p>

System tells a Ruby program what it's running on: the operating system, how many CPUs it has and how many it may use,
how much memory there is, and how long the machine has been up. It also says how busy it is, what's mounted and what
is in the environment. It asks the platform's own sources for each answer, so there's nothing to compile and nothing else to
install.

Ryan Scott Lewis and I wrote it in 2010, because my research needed a program to know what kind of machine it was on and
how much it could ask of it. It sat quietly for years while people kept finding it, so this release brings it up to date
and finally builds the memory, uptime, load and disk parts the old README promised. Anything written against 0.1.3
should still work, and [the changelog](CHANGELOG.md) lists every place an answer changed.

## Status

Supported: Ruby 3.1 and later, on Linux, macOS and Windows, on MRI.

1.0.0 is the version this tree builds.

Usable. CI checks every answer against the platform's own tools on all three, weekly as well as on every push.

<!-- claims:start -->
- **correct on the matrix**: 100 (100 to 100), worst case 100. Every answer matches what the platform's own tools say, on every system CI runs.
- **cheap calls**: microseconds a call, once required 0.122 (0.079 to 0.18), worst case 0.18; milliseconds to require 18.82 (15.4 to 66.64), worst case 66.64; milliseconds to the first answer 25.18 (21.76 to 73.28), worst case 73.28. Quick: once loaded, a call costs well under a microsecond.
- **light**: 87 (87 to 87), worst case 87. 87 KiB installed, with nothing else to install.
<!-- claims:end -->

The measurements behind those figures, and what each was compared against, are in
[docs/evidence.md](docs/evidence.md).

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

The OS name is a Symbol, so `System::OS.name == System::OS::OSX` and a `case` over the names both work.
`System::CPU.count` is the CPUs installed; `System::CPU.usable` is how many this process may actually use, which is
fewer under `taskset`, a container or a JVM limit. Memory answers a container's own limit where there is one, because
that's what the process is held to. If a platform tool hangs, the call gives up after a deadline and says so, instead of
waiting forever.

## Working on it

```console
$ bundle install
$ bundle exec rake                      # the style the project holds itself to, then the suite
$ bundle exec rspec                     # the suite alone
$ ruby script/packaging_check.rb        # build the gem, install it in an empty directory, run the example above
$ ruby script/dependents.rb --gems      # the gems that depend on this one, and the projects found calling it
```

JRuby runs in CI on Linux and macOS; it doesn't pass on Windows yet. If you add an answer, add the example in
`spec/system/platform_spec.rb` that checks it against the platform's own tool.

## Licence

Copyright © 2009-2026 Roja Buck and Ryan Scott Lewis. The MIT licence, see [LICENSE](LICENSE) for the details.
