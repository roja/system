# frozen_string_literal: true

require 'spec_helper'

# The README's example is the only documentation most callers read, so a call it makes has to keep working and has to
# answer what the comment beside it says: a method renamed, removed or answering another kind fails here rather than
# in their application.
# Each call the example makes, and the kinds of answer its comment promises. A call in the example with no row here
# fails, so the README and this table move together, and a row here answers against this library rather than being read
# as prose.
EXAMPLE_CLAIMS = {
  'System::Ruby.java?' => [-> { System::Ruby.java? }, [true, false]],
  'System::Ruby.jruby?' => [-> { System::Ruby.jruby? }, [true, false]],
  'System::OS.name' => [-> { System::OS.name }, [Symbol]],
  'System::OS.linux?' => [-> { System::OS.linux? }, [true, false]],
  'System::OS.unix?' => [-> { System::OS.unix? }, [true, false]],
  'System::CPU.count' => [-> { System::CPU.count }, [Integer]],
  'System::CPU.usable' => [-> { System::CPU.usable }, [Integer]],
  'System::Memory.total_bytes' => [-> { System::Memory.total_bytes }, [Integer]],
  'System::Memory.available_bytes' => [-> { System::Memory.available_bytes }, [Integer, nil]],
  'System::Uptime.seconds' => [-> { System::Uptime.seconds }, [Integer, nil]],
  'System::LoadAverage.one_minute' => [-> { System::LoadAverage.one_minute }, [Float, nil]],
  'System::Filesystem.mounts' => [-> { System::Filesystem.mounts }, [Array, nil]],
  'System::Environment.exist?("HOME")' => [-> { System::Environment.exist?('HOME') }, [true, false]],
  'System::Environment.path' => [-> { System::Environment.path }, [String, nil]],
  'System::Environment.executable_exists?("ruby")' => [-> { System::Environment.executable_exists?('ruby') },
                                                       [true, false]]
}.freeze

RSpec.describe 'the README example' do
  # The README is UTF-8 by definition, whatever locale the suite runs under.
  def readme
    File.read(Pathname.new(__dir__).join('..', '..', 'README.md'), :encoding => Encoding::UTF_8)
  end

  # The ruby block under Usage, which is the one a caller copies out.
  def example
    usage = readme[/^## Usage$(.*)\z/m, 1]

    usage[/^```ruby\n(.*?)^```/m, 1]
  end

  # The calls the example makes, without the `require` above them or the comments beside them.
  def calls
    stripped = example.lines.map { |line| line.split('# =>').first.strip }

    stripped.reject { |line| line.empty? || line.start_with?('require') }
  end

  # A kind is a class, or a value an answer may be.
  def of_kind?(answer, kinds)
    kinds.any? { |kind| kind.is_a?(Module) ? answer.is_a?(kind) : answer == kind }
  end

  # Whether this host states a total memory, which the example asks the library for. A host that states none is one the
  # library refuses on, by raising {System::Memory::UnknownTotal} and naming everything it tried, and that refusal is
  # an answer rather than a fault: the example states the gap there rather than reporting a README that does not run.
  def states_total_memory?
    System::Memory.total_bytes
    true
  rescue System::Memory::UnknownTotal
    false
  end

  # The Status section, which ships inside the gem and is read before anything else is installed.
  def status
    readme[/^## Status\n(.*?)(?=^## )/m, 1].to_s
  end

  it 'names the version this tree builds, which is the version a release publishes' do
    version_file = Pathname.new(__dir__).join('..', '..', 'lib', 'system', 'version.rb')
    version = File.read(version_file)[/VERSION = '([^']+)'/, 1]

    expect(status).to include(version)
  end

  # What `gem install system` answers changes at the publish, so a sentence about the published gem has to name a
  # constraint that keeps answering the release it names rather than whatever is newest.
  it 'asks RubyGems for a version constraint rather than for whatever is newest' do
    promises = status.lines.select { |line| line.include?('gem install') }

    expect(promises.reject { |line| line.include?('~>') }).to be_empty
  end

  it 'runs against this library, in a fresh interpreter' do
    skip 'this host states no total memory' unless states_total_memory?

    lib = Pathname.new(__dir__).join('..', '..', 'lib').expand_path

    output, status = InlineScript.run(example, '-I', lib.to_s)

    expect(status).to be_success, "the README example failed:\n#{output}"
  end

  it 'shows no call whose answer no example here states the kind of' do
    expect(calls).to match_array(EXAMPLE_CLAIMS.keys)
  end

  it 'answers each call with the kind of answer the comment beside it promises' do
    skip 'this host cannot read what a child writes' unless ChildOutput.reads?

    answered = EXAMPLE_CLAIMS.map { |call, (answer, kinds)| [call, answer.call, of_kind?(answer.call, kinds)] }

    expect(answered.reject(&:last)).to be_empty
  end
end
