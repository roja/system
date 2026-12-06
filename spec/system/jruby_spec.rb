# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'open3'
require 'tmpdir'
require 'fileutils'

# JRuby reports its platform as "java", so the entry point took its Java branch on every JRuby: it required `java` and
# imported `java.lang.System` after this library had defined its own `System`, and the import reopened the Java proxy
# class, leaving `System::VERSION` and every module under it missing.
#
# A plain Ruby cannot become JRuby, but it can be given the two things that branch reads: JRuby's platform string, and a
# `java` package whose `System` is whatever the import is handed. The import itself is replaced with one that stops the
# run, so a require that still takes the branch fails here on any runner rather than on a JRuby job.
RSpec.describe 'the entry point on a Java interpreter' do
  # The interpreter the gem is loaded into.
  def program
    <<~RUBY
      require 'json'

      Object.send(:remove_const, :RUBY_PLATFORM)
      Object.const_set(:RUBY_PLATFORM, 'java')

      module FakePackage
        def self.lang
          self
        end

        def self.System
          :java_lang_system
        end
      end

      module Kernel
        def java
          FakePackage
        end

        def java_import(*names)
          abort "the entry point imported \#{names.join(', ')}"
        end
      end

      require 'system'

      abort 'the entry point answered no version' unless System::VERSION.is_a?(String)
      abort 'the entry point named no operating system' unless System::OS.name.is_a?(Symbol)

      print JSON.generate([System::OS.name, System::OS.unix?])
    RUBY
  end

  # Where the gem under test, and the `java` the entry point would require, are found.
  def load_path
    [Pathname.new(__dir__).join('..', '..', 'lib').expand_path.to_s]
  end

  it 'answers the host it is actually running on, and imports nothing' do
    output, status = Open3.capture2e(RbConfig.ruby, *load_path.flat_map { |path| ['-I', path] }, '-e', program)

    expect(status).to be_success, output
    expect(JSON.parse(output)).to eq([System::OS.name.to_s, System::OS.unix?])
  end
end
