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
  'System::OS.distribution' => [-> { System::OS.distribution }, [Symbol, nil]],
  'System::OS.version' => [-> { System::OS.version }, [String, nil]],
  'System::OS.like?(:debian)' => [-> { System::OS.like?(:debian) }, [true, false]],
  'System::OS.linux?' => [-> { System::OS.linux? }, [true, false]],
  'System::OS.unix?' => [-> { System::OS.unix? }, [true, false]],
  'System::CPU.count' => [-> { System::CPU.count }, [Integer]],
  'System::CPU.physical' => [-> { System::CPU.physical }, [Integer, nil]],
  'System::CPU.usable' => [-> { System::CPU.usable }, [Integer]],
  'System::CPU.quota' => [-> { System::CPU.quota }, [Float, nil]],
  'System::CPU.available' => [-> { System::CPU.available }, [Integer]],
  'System::CPU.cores' => [-> { System::CPU.cores }, [Array]],
  'System::CPU.architecture' => [-> { System::CPU.architecture }, [Symbol, nil]],
  'System::CPU.translated?' => [-> { System::CPU.translated? }, [true, false, nil]],
  'System::Memory.total_bytes' => [-> { System::Memory.total_bytes }, [Integer]],
  'System::Memory.available_bytes' => [-> { System::Memory.available_bytes }, [Integer, nil]],
  'System::Uptime.seconds' => [-> { System::Uptime.seconds }, [Integer, nil]],
  'System::LoadAverage.one_minute' => [-> { System::LoadAverage.one_minute }, [Float, nil]],
  'System::Filesystem.mounts' => [-> { System::Filesystem.mounts }, [Array, nil]],
  'System::Filesystem.usage(Dir.pwd)' => [-> { System::Filesystem.usage(Dir.pwd) },
                                          [System::Filesystem::Mount, nil]],
  'System::Environment.exist?("HOME")' => [-> { System::Environment.exist?('HOME') }, [true, false]],
  'System::Environment.path' => [-> { System::Environment.path }, [String, nil]],
  'System::Environment.executable_exists?("ruby")' => [-> { System::Environment.executable_exists?('ruby') },
                                                       [true, false]],
  'System::Environment.language' => [-> { System::Environment.language }, [Symbol, nil]]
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

  # The commands the documentation shows for the scripts, taken from the console blocks of the README and of the notes
  # beside it: a command in those blocks is one a contributor copies and runs, where the same words in a sentence are
  # prose about it.
  def script_commands
    %w[README.md NOTES.md]
      .flat_map { |name| File.read(Pathname.new(__dir__).join('..', '..', name), :encoding => Encoding::UTF_8) }
      .flat_map { |text| text.scan(/^```(?:console|sh)\n(.*?)^```/m).flatten }
      .flat_map(&:lines)
      .filter_map { |line| line[%r{\A\$ (ruby script/\S+\.rb[^#]*)}, 1] }
      .map(&:strip)
  end

  # The banner at the top of a script, which is where it states the commands and the options it takes.
  def banner_of(script)
    Pathname.new(__dir__).join('..', '..', script).readlines
            .take_while { |line| line.start_with?('#') || line.strip.empty? }
            .join
  end

  def options_in(text)
    text.scan(/--[a-z][a-z-]*/)
  end

  # Whether a text shows an option taking a value, as `--gems DIR` does where `--offline` is stated alone: what follows
  # the option is a word rather than a comment or the end of the line.
  def takes_a_value?(text, option)
    text.match?(/#{Regexp.escape(option)}[ \t]+[^#\s]/)
  end

  # Whether the banner answers for an option in the shape the command gives it. An option the banner does not state, or
  # one it states taking a value that the command leaves out, is a command a reader runs and the script refuses.
  def answers_for?(banner, command, option)
    options_in(banner).include?(option) && (!takes_a_value?(banner, option) || takes_a_value?(command, option))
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

  # The commands beside the example are the other half of what a contributor copies, and one of them could not run: the
  # README showed `ruby script/dependents.rb --gems` while the script's banner states `--gems DIR`, so the command
  # answered `missing argument: --gems` and exited 2 under a comment describing the answer the plain command gives. The
  # banner is the script's own statement of what it takes, so the two are held together here rather than in a reading.
  it 'shows no script command with an option the script does not state in the shape the command gives it' do
    refused = script_commands.flat_map do |command|
      banner = banner_of(command[%r{script/[\w-]+\.rb}])

      options_in(command).reject { |option| answers_for?(banner, command, option) }
                         .map { |option| "#{command}: #{option}" }
    end

    expect(refused).to be_empty, "a documented command a reader cannot run:\n#{refused.join("\n")}"
  end
end
