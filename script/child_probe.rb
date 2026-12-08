# frozen_string_literal: true

# Temporary diagnostic: what a child start answers on a host the suite cannot pass yet. Removed before this lands.

require 'rbconfig'

puts "PROBE platform: #{RUBY_PLATFORM}, jruby: #{defined?(JRUBY_VERSION) ? JRUBY_VERSION : 'no'}"

# A start that reads the child's own standard output, the way the library would start a child on a host whose
# `Process.spawn` drops its redirect options.
def popen_start(environment, command, deadline)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  reader = IO.popen([environment, *command], 'rb')
  output = +''
  expiry = started + deadline

  loop do
    remaining = expiry - Process.clock_gettime(Process::CLOCK_MONOTONIC)
    if remaining <= 0 || !reader.wait_readable(remaining)
      Process.kill('KILL', reader.pid)
      elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2)
      return "timed_out and killed after #{elapsed}s"
    end

    chunk = reader.read_nonblock(4096, :exception => false)
    break if chunk.nil?
    next if chunk == :wait_readable

    output << chunk
  end

  output
rescue SystemCallError => e
  "cannot_start: #{e.class}"
ensure
  begin
    reader&.close unless reader.nil? || reader.closed?
  rescue StandardError => e
    puts "PROBE close: raised #{e.class}: #{e.message.slice(0, 120)}"
  end
end

def show(label)
  value = begin
    yield
  rescue Exception => e # rubocop:disable Lint/RescueException
    "raised #{e.class}: #{e.message.to_s.slice(0, 200)}"
  end
  puts "PROBE #{label}: #{value.inspect}"
end

show('quotes') { popen_start({ 'LC_ALL' => 'C' }, [RbConfig.ruby, '-e', 'print ENV.fetch("LC_ALL", "unset")'], 30) }
show('percent q') { popen_start({ 'LC_ALL' => 'C' }, [RbConfig.ruby, '-e', 'print ENV.fetch(%q{LC_ALL}, %q{unset})'], 30) }
show('two lines') { popen_start({ 'LC_ALL' => 'C' }, [RbConfig.ruby, '-e', "print 1\nprint 2"], 30) }
show('bytes') { popen_start({ 'LC_ALL' => 'C.UTF-8' }, [RbConfig.ruby, '-e', 'print "caf\\xC3\\xA9"'], 30) }
show('hangs') { popen_start({ 'LC_ALL' => 'C' }, [RbConfig.ruby, '-e', 'Kernel.loop { Kernel.sleep 1 }'], 3) }
show('missing') { popen_start({ 'LC_ALL' => 'C' }, ['a-program-no-host-has'], 5) }
show('waits then answers') do
  popen_start({ 'LC_ALL' => 'C' }, [RbConfig.ruby, '-e', 'Kernel.sleep 2; print 42'], 30)
end
