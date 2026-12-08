# frozen_string_literal: true

# Temporary diagnostic: what a child start answers on a host the suite cannot pass yet. Removed before this lands.

require 'rbconfig'

puts "PROBE platform: #{RUBY_PLATFORM}, jruby: #{defined?(JRUBY_VERSION) ? JRUBY_VERSION : 'no'}"

# Read a child's own standard output until it closes it or overruns, then kill it.
def collect_popen(reader, expiry, started)
  output = +''

  loop do
    remaining = expiry - Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return timeout_answer(reader, started) if remaining <= 0 || !reader.wait_readable(remaining)

    chunk = reader.read_nonblock(4096, :exception => false)
    break if chunk.nil?
    next if chunk == :wait_readable

    output << chunk
  end

  output
end

def timeout_answer(reader, started)
  Process.kill('KILL', reader.pid)
  elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2)
  "timed_out and killed after #{elapsed}s"
end

# A start that reads the child's own standard output, the way the library would start a child on a host whose
# `Process.spawn` drops its redirect options.
def popen_start(environment, command, deadline)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  reader = IO.popen([environment, *command], 'rb')

  collect_popen(reader, started + deadline, started)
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

def probe(environment, script, deadline = 30)
  popen_start({ 'LC_ALL' => environment }, [RbConfig.ruby, '-e', script], deadline)
end

show('quotes') { probe('C', 'print ENV.fetch("LC_ALL", "unset")') }
show('percent q') { probe('C', 'print ENV.fetch(%q{LC_ALL}, %q{unset})') }
show('two lines') { probe('C', "print 1\nprint 2") }
show('bytes') { probe('C.UTF-8', 'print "caf\\xC3\\xA9"') }
show('hangs') { probe('C', 'Kernel.loop { Kernel.sleep 1 }', 3) }
show('missing') { popen_start({ 'LC_ALL' => 'C' }, ['a-program-no-host-has'], 5) }
show('waits then answers') { probe('C', 'Kernel.sleep 2; print 42') }
