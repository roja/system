# frozen_string_literal: true

# Temporary diagnostic: which call on a Windows JVM blocks, named as it starts, so a hang says where. Removed before
# anything lands.

require 'rbconfig'

$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))
require 'system'

ENVIRONMENT = { 'LC_ALL' => 'C' }.freeze
RUBY = RbConfig.ruby
MISSING = 'a-program-no-host-has'

# Print the call before it runs, so the last line a step writes names whatever blocked it.
def bounded(label)
  puts "PROBE #{label}: start"
  $stdout.flush
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  value = yield
  elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2)
  puts "PROBE #{label}: #{value.inspect} after #{elapsed}s"
rescue Exception => e # rubocop:disable Lint/RescueException
  puts "PROBE #{label}: raised #{e.class}: #{e.message.to_s.slice(0, 200)}"
ensure
  $stdout.flush
end

# A step that outlives this says so and stops, rather than holding the runner until the job's own limit.
Thread.new do
  sleep 120
  puts 'PROBE watchdog: the step reached 120 seconds, so the last start line above is the call that blocked'
  $stdout.flush
  exit!(1)
end

bounded('popen answers') do
  reader = IO.popen([ENVIRONMENT, RUBY, '-e', 'print 42'], 'rb')
  pid = reader.pid
  waiting = reader.wait_readable(5)
  chunk = reader.read_nonblock(4096, :exception => false)
  reader.close
  "pid #{pid}, readable #{waiting.inspect}, chunk #{chunk.inspect}"
end

bounded('popen repeats') do
  reader = IO.popen([ENVIRONMENT, RUBY, '-e', "print 1\nprint 2"], 'rb')
  waiting = reader.wait_readable(5)
  chunk = reader.read_nonblock(4096, :exception => false)
  reader.close
  "readable #{waiting.inspect}, chunk #{chunk.inspect}"
end

bounded('popen quotes') do
  reader = IO.popen([ENVIRONMENT, RUBY, '-e', 'print "a;b"'], 'rb')
  waiting = reader.wait_readable(5)
  chunk = reader.read_nonblock(4096, :exception => false)
  reader.close
  "readable #{waiting.inspect}, chunk #{chunk.inspect}"
end

bounded('popen missing') do
  reader = IO.popen([ENVIRONMENT, MISSING], 'rb')
  waiting = reader.wait_readable(5)
  reader.close
  "readable #{waiting.inspect}"
end

bounded('popen overruns') do
  reader = IO.popen([ENVIRONMENT, RUBY, '-e', 'Kernel.loop { Kernel.sleep 1 }'], 'rb')
  waiting = reader.wait_readable(2)
  killed = begin
    Process.kill('KILL', reader.pid)
    'kill ok'
  rescue Exception => e # rubocop:disable Lint/RescueException
    "kill raised #{e.class}"
  end
  waited = begin
    Process.wait(reader.pid)
    'wait ok'
  rescue Exception => e # rubocop:disable Lint/RescueException
    "wait raised #{e.class}"
  end
  closed = begin
    reader.close
    'close ok'
  rescue Exception => e # rubocop:disable Lint/RescueException
    "close raised #{e.class}"
  end
  "readable #{waiting.inspect}, #{killed}, #{waited}, #{closed}"
end

bounded('child answers') { System::Helpers::Child.run(RUBY, '-e', 'print 42', :deadline => 10) }

bounded('child overruns') do
  System::Helpers::Child.run(RUBY, '-e', 'Kernel.loop { Kernel.sleep 1 }', :deadline => 3)
rescue System::Helpers::Child::TimedOut
  'TimedOut'
end

bounded('child missing') { System::Helpers::Child.run(MISSING, :deadline => 5) }
