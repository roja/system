# System

A library to easily gather information on the current system environment.

## About

System is a cross-platform and cross-implementation interface to gather system information from the current host.

System offers a simple to use interface to gather an array of information including; OS, CPU, Filesystem, etc.

## Status

0.1.3 is the last released version, from 2012, and it is the one on RubyGems today. This repository is being brought
up to date for a 1.0.0 release: the test suite runs again, CI covers Linux, macOS and Windows across the supported
Rubies, and the gem declares no runtime dependencies. The headline numbers are not measured yet and will be stated
here when they are.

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
System::CPU.count   # => Current number of CPUs, including individual cores
```

The name is a Symbol, and every known OS is also a class (`System::OS::Linux`, `System::OS::OSX`,
`System::OS::Windows`, ...). `System::OS.current` returns the class for the host, so `System::OS.current ==
System::OS::OSX` holds on a Mac where `System::OS.name` is `:osx`.

`System::CPU.count` asks `Etc.nprocessors` first and keeps the first answer for the life of the process, because a
core cannot appear or disappear beneath a running process. The platform files and variables are only the fallback.
Where no path on a host can answer, the count raises `System::CPU::UnknownCount` naming everything it tried, rather
than returning a guess.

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
