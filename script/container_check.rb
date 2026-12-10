# frozen_string_literal: true

# Checks the figures a process is given inside a capped container, where `/proc/meminfo` still states the host's
# memory and the process is killed at the container's limit instead, and where the CPUs it may run on are a subset of
# the ones installed. Run it inside the container:
#
#   docker run --rm --memory=256m --cpuset-cpus=0-1 -v "$PWD:/app" -w /app ruby:3.4 ruby -Ilib script/container_check.rb
#
# It answers a failure, rather than a figure, when either reading is above what the container was started with.

require 'optparse'
require 'system'

# The check reads the container it runs in and takes no options, and it read no command line at all, so `--help`
# ran it and answered with the container's memory limit: a fault of the host named to a caller who asked for usage.
# A command line it cannot read is refused here, before anything is read, and with two rather than the one a host
# that answers wrong exits with, so a reader can tell the two faults apart.
begin
  OptionParser.new do |parser|
    parser.banner = 'usage: ruby -Ilib script/container_check.rb'
  end.parse!
rescue OptionParser::ParseError => e
  warn "container_check: #{e.message} (it takes no options)"
  exit 2
end

unless ARGV.empty?
  warn "container_check: #{ARGV.first} is not an option (it takes no options)"
  exit 2
end

LIMIT = 256 * 1024 * 1024
CPUS = 2

total = System::Memory.total_bytes
available = System::Memory.available_bytes
installed = System::CPU.count
usable = System::CPU.usable

abort "total #{total} is above the #{LIMIT} byte limit" if total > LIMIT

# A host that cannot state what is available answers nil rather than a figure, and a kernel before 3.14 is one: calling
# nil a figure above the limit would name the wrong fault to whoever reads this in a job's log.
abort "available #{available.inspect} states no figure" if available.nil?
abort "available #{available} is above the #{LIMIT} byte limit" if available > LIMIT

# The installed count states the host's processors even here, and the usable count is the cpuset the container was
# started with. A usable count that answered the installed figure would size a thread pool for CPUs it cannot run on.
abort "usable #{usable} is not the #{CPUS} CPU cpuset" unless usable == CPUS
abort "installed #{installed} is fewer than the cpuset" unless installed >= CPUS

puts "total #{total}, available #{available}, limit #{LIMIT}, cpus installed #{installed}, usable #{usable}"
