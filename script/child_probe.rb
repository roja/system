# frozen_string_literal: true

# Temporary diagnostic: what a child start answers on a host the suite cannot pass yet. Removed before this lands.

require 'rbconfig'
require 'tempfile'

$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))
require 'system'

def show(label)
  value = begin
    yield
  rescue Exception => e # rubocop:disable Lint/RescueException
    "raised #{e.class}: #{e.message.to_s.slice(0, 300)}"
  end
  puts "PROBE #{label}: #{value.inspect}"
end

# Start a command with both of its streams on one file, so nothing depends on a pipe being read.
def run_to_file(*command)
  file = Tempfile.new('probe')
  file.close
  pid = Process.spawn({ 'LC_ALL' => 'C' }, *command, :out => [file.path, 'w'], :err => %i[child out])
  _, status = Process.waitpid2(pid)
  bytes = File.binread(file.path)
  "status #{status.exitstatus}, #{bytes.bytesize} bytes #{bytes.inspect.slice(0, 200)}"
ensure
  file&.unlink
end

puts "PROBE jruby: #{defined?(JRUBY_VERSION) ? JRUBY_VERSION : 'not jruby'}"
puts "PROBE platform: #{RUBY_PLATFORM}"
puts "PROBE ruby: #{RbConfig.ruby}"
puts "PROBE install name: #{RbConfig::CONFIG['ruby_install_name']}"
puts "PROBE exeext: #{RbConfig::CONFIG['EXEEXT']}"
puts "PROBE bindir: #{RbConfig::CONFIG['bindir']}"
puts "PROBE gem ruby: #{Gem.ruby}"
puts "PROBE spawn: #{Process.respond_to?(:spawn)}"
puts "PROBE popen3: #{defined?(Open3) ? 'loaded' : 'not loaded'}"
puts "PROBE comspec: #{ENV.fetch('COMSPEC', nil)}"
puts "PROBE null: #{File::NULL}"

show('file one line') { run_to_file(RbConfig.ruby, '-e', 'print 42') }
show('file two lines') { run_to_file(RbConfig.ruby, '-e', "print 1\nprint 2") }
show('file args') { run_to_file(RbConfig.ruby, '-e', 'print ARGV.inspect', 'a b', 'c') }

show('child one line') { System::Helpers::Child.run(RbConfig.ruby, '-e', 'print 42', :deadline => 10) }
show('child two lines') { System::Helpers::Child.run(RbConfig.ruby, '-e', "print 1\nprint 2", :deadline => 10) }
show('child hangs') { System::Helpers::Child.run(RbConfig.ruby, '-e', 'Kernel.loop { Kernel.sleep 1 }', :deadline => 3) }
show('child missing') { System::Helpers::Child.run('a-program-no-host-has', :deadline => 5) }

show('popen') { IO.popen([RbConfig.ruby, '-e', 'print 42'], &:read) }
show('popen err') do
  IO.popen([RbConfig.ruby, '-e', 'warn "boom"; print 42'], :err => %i[child out], &:read)
end
show('system') do
  file = Tempfile.new('probe')
  file.close
  status = system(RbConfig.ruby, '-e', 'print 42', :out => [file.path, 'w'], :err => File::NULL)
  "status #{status.inspect}, #{File.binread(file.path).inspect}"
end
