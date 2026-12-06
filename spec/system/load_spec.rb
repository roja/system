# frozen_string_literal: true

require 'spec_helper'
require 'bundler'
require 'open3'
require 'tmpdir'

# Requiring the library must not boot Bundler: it used to, which made `require 'system'` raise
# Bundler::GemNotFound inside any application whose Gemfile names a gem that is not installed.
RSpec.describe 'Requiring the library' do
  it 'loads inside a Bundler-managed application whose Gemfile cannot resolve' do
    lib = Pathname.new(__dir__).join('..', '..', 'lib').expand_path

    Dir.mktmpdir do |dir|
      gemfile = Pathname.new(dir).join('Gemfile')
      gemfile.write("source 'https://rubygems.org'\n\ngem 'a-gem-that-is-not-installed'\n")

      output, status = Bundler.with_unbundled_env do
        Open3.capture2e({ 'BUNDLE_GEMFILE' => gemfile.to_s },
                        RbConfig.ruby, '-I', lib.to_s,
                        '-e', 'require "system"; print System::VERSION')
      end

      expect(status).to be_success, "require 'system' failed inside a Bundler application:\n#{output}"
      expect(output).to eq System::VERSION
    end
  end
end
