# frozen_string_literal: true

require 'spec_helper'

# A caller who asks one question pays for the files that answer it. The entry point registers each component rather than
# reading it, so `require 'system'` reads the entry, the version and the 0.1 layer, and a component's file arrives when
# a caller first names the constant. Both examples run in a fresh interpreter: this suite's own process has already
# loaded every file, so `$LOADED_FEATURES` here would say nothing about what a caller pays.
RSpec.describe 'loading the library' do
  # The files a require must not read: every component, and the adapter `CPU` reads when it is named.
  def components
    %w[adapter.rb child.rb counters.rb core.rb cpu.rb dimensions.rb environment.rb filesystem.rb has_attributes.rb
       load_average.rb memory.rb os.rb powershell.rb ruby.rb uptime.rb]
  end

  # Where the child interpreter below finds the tree under test, and what it counts as a file of this library.
  def lib
    Pathname.new(__dir__).join('..', '..', 'lib').expand_path.to_s
  end

  # What the child had read of this library at each point it printed, by file name, beside how it ended.
  def read_across(script)
    output, status = InlineScript.run(script, '-I', lib, :environment => { 'SYSTEM_LIB' => lib })
    read = output.lines.map(&:chomp).filter_map { |line| line.split(': ', 2) if line.include?(': ') }
                 .to_h.transform_values { |names| names.split(', ') }

    [read, output, status]
  end

  # The child counts only files under the library it was pointed at, so a gem of the same name elsewhere on the load
  # path cannot be mistaken for this tree.
  def header
    <<~RUBY
      def loaded
        $LOADED_FEATURES.select { |file| file.start_with?(ENV.fetch('SYSTEM_LIB')) }
                         .map { |file| File.basename(file) }.sort.join(', ')
      end
    RUBY
  end

  it 'reads no component for the entry require alone, and one when a caller names it' do
    script = header + <<~RUBY
      require 'system'

      puts "entry: \#{loaded}"
      System::Memory
      puts "named: \#{loaded}"
    RUBY

    read, output, status = read_across(script)
    expect(status).to be_success, "the run failed:\n#{output}"

    entry, named = read.values_at('entry', 'named')

    expect(entry & components).to be_empty
    expect(entry).to include('version.rb')
    expect(named).to include('memory.rb')
    expect(named).not_to include('filesystem.rb')
  end

  it 'resolves every public constant from its own file, in an interpreter that has called nothing' do
    script = header + <<~RUBY
      require 'system'

      puts "before: \#{loaded}"

      names = %w[OS CPU Memory Uptime LoadAverage Filesystem Environment Dimensions Ruby
                 Helpers::Child Helpers::Powershell Helpers::HasAttributes]
      names.each { |name| name.split('::').inject(System) { |held, part| held.const_get(part) } }

      puts "after: \#{loaded}"
      puts "names: \#{names.sort.join(', ')}"
    RUBY

    read, output, status = read_across(script)
    expect(status).to be_success, "a constant did not resolve:\n#{output}"

    before, after, names = read.values_at('before', 'after', 'names')

    expect(names).to eq(%w[CPU Dimensions Environment Filesystem Helpers::Child Helpers::HasAttributes
                           Helpers::Powershell LoadAverage Memory OS Ruby Uptime])
    expect(before & components).to be_empty
    expect(components - after).to be_empty
  end
end
