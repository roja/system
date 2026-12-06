# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'tmpdir'
require 'fileutils'

# The dependents check is the only thing that says a published caller still works, so these examples hand it dependents
# whose calls answer something else and check that it refuses rather than printing ok. The gems are stand-ins that make
# the same call as the three published ones, because the check's own table is what is under test here; the real three
# run against this tree in CI.
RSpec.describe 'the dependents check' do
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

  it 'refuses a dependent whose count fell back to its own rescue' do
    Dir.mktmpdir('system-dependents') do |temporary|
      dependents(File.join(temporary, 'gems'))
      # The first call raises, which is what the dependent's `rescue 8` turns into a thread count of eight.
      library(File.join(temporary, 'lib'), :count => '(raise "no count" if @asked.nil? && (@asked = true); 4)')

      output, status = check('--gems', File.join(temporary, 'gems'), '--lib', File.join(temporary, 'lib'))

      expect(status).not_to be_success, output
      expect(output).to include('rbgo').and include('8')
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
end
