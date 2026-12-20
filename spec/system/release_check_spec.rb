# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# The release check is the gate a publish runs, and it was the one script here with no example holding any of its
# refusals. A gate that answers green on a tree it should refuse is worth less than no gate, because someone reads the
# green: the 8 Dec fault in `script/release_notes.rb --check` was exactly that shape, an instrument that exited 0 having
# opened nothing. These examples hand it the five faults it exists to refuse, one at a time, and the three answers that
# are not faults: a tree whose four documents agree, a recorded RubyGems answer read as the list it states, and a query
# the caller deliberately skipped.
RSpec.describe 'the release check', :slow do
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check in this tree, run against a tree of the example's choosing. Every example answers the RubyGems query
  # itself, so no example reads the network and none of them depends on what the registry carries today. `extra` is
  # for the command lines that are not one of the three answers: an option handed no value, which the check refuses.
  def check(root:, published: nil, answer: nil, offline: false, extra: [])
    arguments = [repository.join('script', 'release_check.rb').to_s, '--root', root.to_s]
    arguments += ['--published', published] if published
    arguments += ['--published-answer', answer.to_s] if answer
    arguments << '--offline' if offline
    Open3.capture2e(RbConfig.ruby, *arguments, *extra)
  end

  # A tree with the four documents the check reads: the version it would publish, a CHANGELOG whose newest entry names
  # that version, one library file carrying a tag, and a gemspec for the name. Each argument is the fault the example
  # plants, and the defaults are the tree that passes.
  def fixture(into, version: "VERSION = '1.0.0'", changelog: "## [1.0.0] - 2026-12-06\n\nFirst release.\n",
              tag: '@since 1.0.0')
    FileUtils.mkdir_p(into.join('lib', 'system'))
    into.join('lib', 'system', 'version.rb').write(<<~RUBY)
      # frozen_string_literal: true

      class System
        #{version}
      end
    RUBY
    into.join('lib', 'system', 'thing.rb').write(<<~RUBY)
      # frozen_string_literal: true

      class System
        # A method the release notes describe.
        #
        # #{tag}
        def self.thing
          :thing
        end
      end
    RUBY
    into.join('CHANGELOG.md').write("# Changelog\n\n#{changelog}")
    into.join('release_fixture.gemspec').write(<<~SPEC)
      Gem::Specification.new do |s|
        s.name = 'release-fixture'
        s.version = '1.0.0'
        s.summary = 'a tree for the release check to read'
        s.authors = ['an example']
        s.files = ['lib/system/version.rb']
        s.license = 'MIT'
      end
    SPEC
    into
  end

  # Every answer RubyGems could give that is not the list it was asked for. The 8 Dec fault was the first of these: a
  # name the registry has never carried answers 404 with a sentence and a zero from curl, and reading that as a list of
  # no versions passed a release that had not been placed among anything.
  def answer(into, body)
    path = into.join('answer.json')
    path.write(body)
    path
  end

  it 'passes a tree whose version, CHANGELOG, tags and published versions agree, and says what is releasable' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      output, status = check(:root => root, :published => '0.1.3')

      expect(status).to be_success, output
      expect(output).to include('ok: the CHANGELOG names the version in version.rb')
      expect(output).to include('ok: every @since and @deprecated names a released version')
      expect(output).to include('ok: the version is above every published one')
      expect(output).to match(/^releasable: 1\.0\.0$/)
    end
  end

  it 'refuses a version.rb that states no version, rather than comparing nothing with anything' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary), :version => 'VERSION = 1.0')
      output, status = check(:root => root, :published => '0.1.3')

      expect(status).not_to be_success
      expect(output).to include('refused: version.rb states a version: it states none')
      expect(output).not_to include('releasable')
    end
  end

  it 'refuses a tree with no CHANGELOG' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      root.join('CHANGELOG.md').delete
      output, status = check(:root => root, :published => '0.1.3')

      expect(status).not_to be_success
      expect(output).to include('refused: the CHANGELOG exists: there is no CHANGELOG.md')
    end
  end

  it 'refuses a CHANGELOG whose newest entry trails version.rb, naming both versions' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary), :changelog => "## [0.9.0] - 2026-11-01\n\nAn older release.\n")
      output, status = check(:root => root, :published => '0.1.3')

      expect(status).not_to be_success
      expect(output).to include('its newest entry is 0.9.0 and version.rb ships 1.0.0')
    end
  end

  it 'refuses a tag naming a version the CHANGELOG has no entry for, naming the tag and its file' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary), :tag => '@since 2.0.0')
      output, status = check(:root => root, :published => '0.1.3')

      expect(status).not_to be_success
      expect(output).to include('refused: every @since and @deprecated names a released version')
      expect(output).to include('2.0.0 in lib/system/thing.rb')
    end
  end

  it 'refuses a version RubyGems already publishes' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      output, status = check(:root => root, :published => '0.1.3,1.0.0')

      expect(status).not_to be_success
      expect(output).to include('refused: the version is above every published one: 1.0.0 is already published')
    end
  end

  it 'refuses a version below the newest one published, which would be a second gem under one number' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      output, status = check(:root => root, :published => '0.1.3,2.0.0')

      expect(status).not_to be_success
      expect(output).to include('1.0.0 is below 2.0.0, which is already published')
    end
  end

  # A skipped check has to say it was skipped. Printing ok beside a query nobody made is the silence the 8 Dec fault
  # was made of, and a reader cannot otherwise tell a version placed among the published ones from one never placed.
  it 'says the published check was skipped under --offline, rather than printing ok beside a query nobody made' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      output, status = check(:root => root, :offline => true)

      expect(status).to be_success, output
      expect(output).to include('skipped: the version is above every published one')
      expect(output).not_to include('ok: the version is above every published one')
    end
  end

  it 'refuses an answer that is not a list of versions, rather than reading it as nothing published' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      recorded = answer(root, '{"error":"This rubygem could not be found."}')
      output, status = check(:root => root, :answer => recorded)

      expect(status).not_to be_success
      expect(output).to include('refused: the published versions: the RubyGems query failed')
      expect(output).to include('the answer is not a list of versions')
      expect(output).not_to include('releasable')
    end
  end

  it 'reads a recorded answer as the versions it lists, so the reading half has a seam of its own' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      recorded = answer(root, '[{"number":"0.1.3"},{"number":"0.1.2"}]')
      output, status = check(:root => root, :answer => recorded)

      expect(status).to be_success, output
      expect(output).to include('ok: the version is above every published one')
    end
  end

  it 'refuses an entry of the answer that names no version' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      recorded = answer(root, '[{"number":"0.1.3"},{"built_at":"2012-11-20"}]')
      output, status = check(:root => root, :answer => recorded)

      expect(status).not_to be_success
      expect(output).to include('an entry of the answer names no version')
    end
  end

  it 'refuses an option given no value in one line, and says which options there are' do
    Dir.mktmpdir('system-release') do |temporary|
      root = fixture(Pathname.new(temporary))
      output, status = check(:root => root, :extra => ['--published'])

      expect(status.exitstatus).to eq(2)
      expect(output).to include('release_check: missing argument: --published')
      expect(output).to include('--published-answer FILE, --root DIR')
    end
  end
end
