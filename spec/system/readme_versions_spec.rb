# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# The gemspec ships `README.md`, so the copy a reader installs with the gem is the one they read, and a version named
# there that RubyGems does not carry sends them to `gem install -v`, which answers that there is no such version. The
# 2.0.0 README did exactly that about 1.0.0, and it was found by reading the file rather than by a check, so a check is
# worth what the faults it refuses are worth: these examples hand it the sentence that shipped, a README naming only
# versions a caller can install, one naming the Ruby versions it supports beside its own, an answer recorded from
# RubyGems, a tree with no README, a tree whose version file cannot be read, a README of letters outside ASCII read
# under a bare C locale, and this tree's own README.
RSpec.describe 'the README versions check', :slow do
  # The tree the check in this checkout belongs to.
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check in this tree, run the way a contributor runs it: at this tree, or at one an example built. An example that
  # is about the locale hands the child one, because that is what decides the encoding a file is read in.
  def check(*arguments, environment: {})
    Open3.capture2e(environment, RbConfig.ruby, repository.join('script', 'readme_versions.rb').to_s, *arguments)
  end

  # A tree with a version file and the README an example wrote, both as bytes, because a text write on Windows turns
  # every newline into two and a line number is what this check reports.
  def fixture(into, readme:, version: '2.0.0')
    FileUtils.mkdir_p(into.join('lib', 'system'))
    into.join('lib', 'system', 'version.rb').write(<<~LIBRARY)
      # frozen_string_literal: true

      class System
        VERSION = '#{version}'
      end
    LIBRARY
    into.join('README.md').binwrite(readme) unless readme.nil?
    into
  end

  # The answer RubyGems gives for this gem, as much of it as the check reads.
  def answer(*versions)
    versions.map { |number| { 'number' => number, 'platform' => 'ruby' } }.to_json
  end

  # The sentence that shipped in 2.0.0's README, which names a version nobody can install.
  def shipped
    <<~README
      Install it:

      ```console
      $ gem install system
      ```

      It sat quietly for years while people kept finding it. 1.0.0 kept every 0.1.3 call working; this release
      removes the four it kept.
    README
  end

  it 'refuses the sentence 2.0.0 shipped, naming the version and the line it is on' do
    Dir.mktmpdir('readme-versions') do |temporary|
      root = fixture(Pathname.new(temporary).join('tree'), :readme => shipped)
      output, status = check('--root', root.to_s, '--published', '0.1.0,0.1.1,0.1.3')

      expect(status.exitstatus).to eq(1), output
      expect(output).to include('names 1.0.0')
      expect(output).to include('README.md:7')
      expect(output).to include('neither published nor the version this tree builds (2.0.0)')
    end
  end

  it 'passes in silence on a README naming only versions a caller can install, including the one it builds' do
    Dir.mktmpdir('readme-versions') do |temporary|
      readme = "On 0.1.3 the calls were named otherwise; this release, 2.0.0, replaces them.\n"
      root = fixture(Pathname.new(temporary).join('tree'), :readme => readme)
      output, status = check('--root', root.to_s, '--published', '0.1.0,0.1.1,0.1.3')

      expect(status).to be_success, output
      expect(output).to be_empty
    end
  end

  it 'reads the Ruby versions a README supports as no gem version at all' do
    Dir.mktmpdir('readme-versions') do |temporary|
      readme = "Supported: Ruby 3.1 to 4.0. That is not a release of this gem.\n"
      root = fixture(Pathname.new(temporary).join('tree'), :readme => readme)
      output, status = check('--root', root.to_s, '--published', '0.1.0,0.1.1,0.1.3')

      expect(status).to be_success, output
      expect(output).to be_empty
    end
  end

  it 'reads a recorded RubyGems answer the way it reads the query, so the fault is the same fault' do
    Dir.mktmpdir('readme-versions') do |temporary|
      into = Pathname.new(temporary)
      root = fixture(into.join('tree'), :readme => shipped)
      recorded = into.join('answer.json')
      recorded.write(answer('0.1.3', '0.1.1', '0.1.0'))
      output, status = check('--root', root.to_s, '--published-answer', recorded.to_s)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include('names 1.0.0')
    end
  end

  it 'refuses an answer that is not a list, rather than reading it as no versions published' do
    Dir.mktmpdir('readme-versions') do |temporary|
      into = Pathname.new(temporary)
      root = fixture(into.join('tree'), :readme => shipped)
      recorded = into.join('answer.json')
      recorded.write("This rubygem could not be found.\n")
      output, status = check('--root', root.to_s, '--published-answer', recorded.to_s)

      expect(status.exitstatus).to eq(2), output
      expect(output).to include('not a list of versions')
    end
  end

  it 'refuses a tree that holds no README, because a check that read nothing verified nothing' do
    Dir.mktmpdir('readme-versions') do |temporary|
      root = fixture(Pathname.new(temporary).join('tree'), :readme => nil)
      output, status = check('--root', root.to_s, '--published', '0.1.3')

      expect(status.exitstatus).to eq(2), output
      expect(output).to include('is not a file this check can read')
    end
  end

  it 'refuses a tree whose version cannot be named, rather than holding the README to that version' do
    Dir.mktmpdir('readme-versions') do |temporary|
      root = fixture(Pathname.new(temporary).join('tree'), :readme => shipped)
      root.join('lib', 'system', 'version.rb').delete
      output, status = check('--root', root.to_s, '--published', '0.1.3')

      expect(status.exitstatus).to eq(2), output
      expect(output).to include('the version this tree builds cannot be named')
    end
  end

  # The suite runs under a bare C locale on one job, and there the check read the README as US-ASCII: the copyright
  # sign in this tree's README was an invalid byte sequence rather than a letter, and the scan stopped before it read a
  # version. The file is UTF-8 whatever the locale says, so this example states a README with a sign of its own and
  # holds the child to that locale, where a fault in the reading shows as a crash rather than as a sentence about a
  # version.
  it 'reads a README with letters outside ASCII under a bare C locale' do
    Dir.mktmpdir('readme-versions') do |temporary|
      readme = "Copyright © 2026 the authors. This release replaces the four calls 0.1.3 kept.\n"
      root = fixture(Pathname.new(temporary).join('tree'), :readme => readme)
      output, status = check('--root', root.to_s, '--published', '0.1.0,0.1.1,0.1.3',
                             :environment => { 'LC_ALL' => 'C', 'LANG' => 'C' })

      expect(status).to be_success, output
      expect(output).to be_empty
    end
  end

  # The reading that found the 1.0.0 sentence, held to the tree rather than to a fixture, so the sentence cannot come
  # back in the copy the gem ships. The published versions are given rather than asked of RubyGems, because the answer
  # this example holds is about this tree's README and not about what the service says on the day it runs.
  it 'passes in silence on this tree\'s own README, with the published versions given' do
    output, status = check('--root', repository.to_s, '--published', '0.1.0,0.1.1,0.1.3')

    expect(status).to be_success, "the README names a version a caller cannot install:\n#{output}"
    expect(output).to be_empty
  end
end
