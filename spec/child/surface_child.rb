# frozen_string_literal: true

require 'json'

# Answers one row of {Surface::ROWS} from the library this process loads, and prints the answers as JSON.
#
# It runs as a child rather than inside the suite because an interpreter's platform and engine are constants the
# library reads when it is asked: presenting another host means replacing them, and only a fresh process can do that
# without changing what every other example sees.
#
# The row arrives on standard input, because JSON carries the double quotes a command line can lose on the way to an
# interpreter that Windows serves through a batch file.
row = JSON.parse($stdin.read)

Object.send(:remove_const, :RUBY_PLATFORM)
Object.const_set(:RUBY_PLATFORM, row.fetch('platform'))
if Object.const_defined?(:RUBY_ENGINE)
  Object.send(:remove_const, :RUBY_ENGINE)
  Object.const_set(:RUBY_ENGINE, row.fetch('engine'))
end
RbConfig::CONFIG['host_os'] = row.fetch('host_os')
RbConfig::CONFIG['build_vendor'] = row.fetch('build_vendor') if row.key?('build_vendor')

require 'system'

# A name is a Symbol, and JSON carries it as its own text.
def named(answer)
  answer.is_a?(Symbol) ? answer.to_s : answer
end

puts JSON.generate(
  'OS.name' => named(System::OS.name),
  'Ruby.name' => named(System::Ruby.name),
  'Ruby.language' => named(System::Ruby.language),
  'Ruby.ruby?' => System::Ruby.ruby?,
  'Ruby.jruby?' => System::Ruby.jruby?
)
