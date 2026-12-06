# frozen_string_literal: true

# Checks the memory figures a process is given inside a capped container, where `/proc/meminfo` still states the
# host's figures and the process is killed at the container's limit instead. Run it inside the container:
#
#   docker run --rm --memory=256m -v "$PWD:/app" -w /app ruby:3.4 ruby -Ilib script/container_check.rb
#
# It answers a failure, rather than a figure, when either reading is above the limit the container was started with.

require 'system'

LIMIT = 256 * 1024 * 1024

total = System::Memory.total_bytes
available = System::Memory.available_bytes

abort "total #{total} is above the #{LIMIT} byte limit" if total > LIMIT
abort "available #{available.inspect} is above the #{LIMIT} byte limit" unless available && available <= LIMIT

puts "total #{total}, available #{available}, limit #{LIMIT}"
