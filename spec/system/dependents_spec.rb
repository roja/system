# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'tmpdir'
require 'fileutils'

# The dependents check is the only thing that says a published caller still works, so these examples hand it dependents
# whose calls answer something else and check that it refuses rather than printing ok. The gems are stand-ins that make
# the same call as the three published ones, because the check's own table is what is under test here; the real three
# run against this tree in CI.
RSpec.describe 'the dependents check', :slow do
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  def check(*arguments)
    Open3.capture2e(RbConfig.ruby, repository.join('script', 'dependents.rb').to_s, *arguments)
  end

  # A gem directory of the name and version the check looks for, holding the file it requires and the line it calls.
  def gem(directory, name, version, file, source)
    path = Pathname.new(directory).join("#{name}-#{version}")
    FileUtils.mkdir_p(path.join('lib', File.dirname(file)))
    path.join('lib', "#{file}.rb").write(source)
    path.join("#{name}.gemspec").write(%(Gem::Specification.new do |s|\n  s.add_dependency "system", "~> 1.0"\nend\n))
  end

  # The three stand-ins, each answering the way the published gem's own line does.
  def dependents(directory, os_name: 'System::OS.name', count: 'System::CPU.count')
    sys_lib_detector(directory, os_name)
    rbgo(directory, count)
    rack_jsonz(directory, count)
  end

  # `SysLibDetector::SystemDetector.get_os_name` answers `System::OS.name`, and nothing else.
  def sys_lib_detector(directory, os_name)
    gem(directory, 'sys_lib_detector', '0.2.2', 'sys_lib_detector/system_detector', <<~RUBY)
      require 'system'
      module SysLibDetector
        class SystemDetector
          def self.get_os_name
            #{os_name}
          end
        end
      end
    RUBY
  end

  # `Rbgo::CoRun::Scheduler` answers `System::CPU.count rescue 8`, so the eighth CPU is a fallback and not a count.
  def rbgo(directory, count)
    gem(directory, 'rbgo', '0.3.3', 'rbgo', <<~RUBY)
      require 'singleton'
      require 'system'
      module Rbgo
        class CoRun
          class Scheduler
            include Singleton
            attr_accessor :num_thread
            def initialize
              self.num_thread = #{count} rescue 8
            end
          end
        end
      end
    RUBY
  end

  # `Rack::Jsonz::CPU#metrics` answers the count as a Float.
  def rack_jsonz(directory, count)
    gem(directory, 'rack-jsonz', '0.0.3', 'rack/jsonz/cpu', <<~RUBY)
      require 'system'
      module Rack
        class Jsonz
          class CPU
            def metrics
              { :count => #{count}.to_f }
            end
          end
        end
      end
    RUBY
  end

  # What this library answers, as the check's child processes see it: a name, a count, and the raising count below.
  def library(directory, os_name: ':faked', count: '4')
    FileUtils.mkdir_p(directory)
    File.write(File.join(directory, 'system.rb'), <<~RUBY)
      class System
        module OS
          def self.name
            #{os_name}
          end
        end

        module CPU
          def self.count
            #{count}
          end
        end
      end
    RUBY
  end

  # A built gem whose version is stated only in its specification, which is the layout of a gem built before this
  # library moved the constant into `lib/system/version.rb`. A release serves a gem of whatever layout it had, so the
  # check has to read the version from the gem rather than from a file it hopes is inside it.
  def built(directory, version: '0.0.7')
    tree = fake_tree(directory, version)
    artefact = Pathname.new(directory).join('fake.gem')
    # RubyGems' own runner, so no `gem` command has to be found on the PATH and no batch file has to be started.
    output, status = Open3.capture2e(RbConfig.ruby, '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)',
                                     '--', 'build', 'fake.gemspec', '--output', artefact.to_s, :chdir => tree.to_s)
    raise "gem build failed:\n#{output}" unless status.success?

    artefact
  end

  # The tree that gem is built from: a library that answers the two questions the dependents ask, and states its version
  # in one place, the specification, with no `lib/system/version.rb` anywhere.
  def fake_tree(directory, version)
    tree = Pathname.new(directory).join('tree')
    FileUtils.mkdir_p(tree.join('lib'))
    File.write(tree.join('lib', 'system.rb'), <<~RUBY)
      class System
        VERSION = #{version.inspect}

        module OS
          def self.name
            :faked
          end
        end

        module CPU
          def self.count
            4
          end
        end
      end
    RUBY
    File.write(tree.join('fake.gemspec'), <<~RUBY)
      Gem::Specification.new do |s|
        s.name = 'fake'
        s.version = #{version.inspect}
        s.summary = 'A stand-in for a gem that states its version in its specification alone.'
        s.authors = ['Nobody']
        s.files = ['lib/system.rb']
        s.require_paths = ['lib']
      end
    RUBY
    tree
  end

  it 'accepts three dependents that answer what this library answers' do
    Dir.mktmpdir('system-dependents') do |temporary|
      dependents(File.join(temporary, 'gems'))
      library(File.join(temporary, 'lib'))

      output, status = check('--gems', File.join(temporary, 'gems'), '--lib', File.join(temporary, 'lib'))

      expect(status).to be_success, output
      expect(output).to include('3 of 3 answered')
      expect(output).to include('~> 1.0')
    end
  end

  # What a dependent declares is printed beside what it answered, and two declarations the three published gems do not
  # make are the ones a reader would meet next: a gemspec naming this library with no requirement, and one that does
  # not name it at all. Both are written here, so the check reads them rather than this suite assuming a text.
  it 'prints a dependent naming this library without a requirement, and one that does not name it' do
    Dir.mktmpdir('system-dependents') do |temporary|
      gems = File.join(temporary, 'gems')
      dependents(gems)
      library(File.join(temporary, 'lib'))
      File.write(File.join(gems, 'sys_lib_detector-0.2.2', 'sys_lib_detector.gemspec'),
                 %(Gem::Specification.new do |s|\n  s.add_dependency 'system'\nend\n))
      File.write(File.join(gems, 'rbgo-0.3.3', 'rbgo.gemspec'),
                 %(Gem::Specification.new do |s|\n  s.add_dependency 'nio4r', '~> 2.0'\nend\n))

      output, status = check('--gems', gems, '--lib', File.join(temporary, 'lib'))

      expect(status).to be_success, output
      expect(output).to include('sys_lib_detector 0.2.2 (any version)')
      expect(output).to include('rbgo 0.3.3 (no requirement stated)')
      expect(output).to include('rack-jsonz 0.0.3 (~> 1.0)')
    end
  end

  # The served copy of a release is a gem of whatever layout that release had, and 0.1.3 states its version in its
  # specification alone. A check that reads `lib/system/version.rb` from inside the gem dies on it with `ENOENT`, which
  # is a check that answered nothing on the file a caller installs.
  it 'answers for a gem that states its version only in its specification' do
    Dir.mktmpdir('system-dependents') do |temporary|
      dependents(File.join(temporary, 'gems'))
      artefact = built(temporary)

      output, status = check('--gem', artefact.to_s, '--gems', File.join(temporary, 'gems'))

      expect(status).to be_success, output
      expect(output).to include('which states 0.0.7')
      expect(output).to include('dependents: 3 of 3 answered')
      expect(output).to include('users: 3 of 3 answered')
    end
  end

  it 'refuses a dependent whose count fell back to its own rescue' do
    Dir.mktmpdir('system-dependents') do |temporary|
      dependents(File.join(temporary, 'gems'))
      # The first call raises, which is what the dependent's `rescue 8` turns into a thread count of eight.
      library(File.join(temporary, 'lib'), :count => '(raise "no count" if @asked.nil? && (@asked = true); 4)')

      output, status = check('--gems', File.join(temporary, 'gems'), '--lib', File.join(temporary, 'lib'))

      expect(status).not_to be_success, output
      expect(output).to include('rbgo').and include('8')
      # Every dependent runs in its own child, so the raising count raises in each of them rather than once: `rbgo` and
      # `rack-jsonz` are refused and `sys_lib_detector`, which asks for the name, answers. The tally is the line a
      # reader takes for the answer, so it counts the one that answered rather than the three it ran.
      expect(output).to include('dependents: 1 of 3 answered')
    end
  end

  # The known users' lines are the ones nobody is watching, so a count that stops being a count has to be refused there
  # too rather than only for the gems.
  it 'refuses the known users when the count is no longer a count' do
    Dir.mktmpdir('system-dependents') do |temporary|
      dependents(File.join(temporary, 'gems'))
      library(File.join(temporary, 'lib'), :count => '0')

      output, status = check('--gems', File.join(temporary, 'gems'), '--lib', File.join(temporary, 'lib'))

      expect(status).not_to be_success, output
      expect(output).to include('users: 0 of 3 answered')
    end
  end

  it 'refuses a dependent whose name is not the Symbol this library gives' do
    Dir.mktmpdir('system-dependents') do |temporary|
      dependents(File.join(temporary, 'gems'), :os_name => ':faked.to_s')
      library(File.join(temporary, 'lib'))

      output, status = check('--gems', File.join(temporary, 'gems'), '--lib', File.join(temporary, 'lib'))

      expect(status).not_to be_success, output
      expect(output).to include('sys_lib_detector').and include('faked')
    end
  end

  # The file a version bump leaves behind is one nothing built, and the release is where it is met: a path this check
  # cannot read is one line naming it, not a RubyGems stack with the extraction buried in it. The example above passes a
  # real gem, so what this states is the refusal rather than a check that always refuses.
  it 'refuses a --gem file it cannot read, naming the path rather than raising from inside RubyGems' do
    Dir.mktmpdir('system-dependents') do |temporary|
      dependents(File.join(temporary, 'gems'))
      absent = Pathname.new(temporary).join('system-1.0.1.gem')

      output, status = check('--gem', absent.to_s, '--gems', File.join(temporary, 'gems'))

      expect(status).not_to be_success
      expect(output).to include("dependents: #{absent} is not a gem this check can read")
      expect(output).not_to include('rubygems/package')
      expect(output).not_to include('script/dependents.rb:')
    end
  end

  # `--gem` takes a path, and an option given none used to reach Pathname as nil, so a reader got a TypeError where the
  # contract is one line naming the option.
  it 'refuses --gem with no value, naming the option, rather than reading nil' do
    output, status = check('--gem')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('--gem')
    expect(output).not_to include('TypeError')
  end
end
