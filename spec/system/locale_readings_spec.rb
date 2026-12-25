# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'json'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# systemd, cron and an image without `LANG` hand a process a bare C locale, and there every file it opens is read as
# US-ASCII unless the check names the encoding it expects. The README, a job's name and a release body are the
# repository's own UTF-8 text, so under that locale a check that inherits the process encoding reads their letters
# outside ASCII as an invalid byte sequence and refuses itself rather than answering about the tree. Three checks have
# done it, and the C-locale job that runs this suite passed over all three because its fixtures were ASCII.
#
# Every example below hands a check the same input twice, once under this suite's own locale and once under the bare C
# locale, and holds the two answers equal: the locale a check is started in must not decide what it reads. The last
# comparison takes the stated encoding back out of a copy of the check, and the two answers must differ, so a check
# that forgets is caught here rather than by the job that noticed.
RSpec.describe 'the checks under a bare C locale', :slow do
  # What systemd, cron and an image without `LANG` hand a process, and what the C-locale job of this suite's workflow
  # exports.
  def bare_locale
    { 'LC_ALL' => 'C', 'LANG' => 'C' }
  end

  # A letter outside ASCII in each of the three inputs, written as escapes so this file itself stays ASCII.
  def copyright
    '©'
  end

  def letters
    'на'
  end

  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # One check, run as a contributor runs it. A check is named by its file, and a copied tree is named when an example
  # has taken its encoding back out. The output is tagged UTF-8 rather than trusted: a child writes the repository's own
  # letters, and the encoding this process gives a captured string is not necessarily the one the bytes are in.
  #
  # `-E` states the encoding Ruby reads files and streams in, and an example that has taken a check's encoding back out
  # states US-ASCII there as well as in the environment. A Unix Ruby answers a bare C locale with US-ASCII already, but
  # a Windows Ruby keeps UTF-8 whatever the locale says, and on that host a crippled check would read the same letters
  # as the whole one and the example would pass over the fault it exists to catch.
  def check(name, arguments, environment: {}, stdin_data: nil, crippled: nil)
    path = Pathname.new(crippled || repository.join('script')).join(name)
    interpreter = crippled ? [RbConfig.ruby, '-EUS-ASCII'] : [RbConfig.ruby]
    output, status = Open3.capture2e(environment, *interpreter, path.to_s, *arguments,
                                     :stdin_data => stdin_data.to_s)
    [output.dup.force_encoding(Encoding::UTF_8), status.exitstatus]
  end

  # A tree whose README and version file each carry a copyright sign, and whose README names a version a caller cannot
  # install, so the answer the locales are held equal on is a fault line rather than silence, and so either file read
  # with the process encoding stops the check before its answer.
  def readme_tree(into)
    into.join('lib', 'system').mkpath
    into.join('lib', 'system', 'version.rb').binwrite(<<~LIBRARY)
      # frozen_string_literal: true

      # #{copyright} 2026 Roja Buck and Ryan Scott Lewis.
      class System
        VERSION = '2.0.0'
      end
    LIBRARY
    into.join('README.md').binwrite("#{copyright} 2026 Roja Buck and Ryan Scott Lewis. 1.0.0 kept every call.\n")
    into
  end

  # What RubyGems answers under the gem's name, as a caller may keep it in a file: the list the query asks for, with
  # an author's name outside ASCII in one entry, which is the text a bare C locale would refuse.
  def answer_fixture(into)
    entries = [{ 'number' => '0.1.0', 'authors' => "Roja #{letters}" },
               { 'number' => '0.1.1' }, { 'number' => '0.1.3' }]
    into.join('answer.json').binwrite(JSON.generate(entries))
    into.join('answer.json')
  end

  # A run as the API answers one, with a job whose name holds letters outside ASCII: the names are the workflow's own
  # text, so one of them is a name like any other.
  def run_fixture(into)
    into.join('run.json').binwrite(JSON.generate({ :conclusion => 'success',
                                                   :jobs => [{ :name => "JRuby #{letters} Windows",
                                                               :conclusion => 'failure' }] }))
    into.join('run.json')
  end

  # The releases the repository carries, with a draft body holding a letter outside ASCII. The commit named is not one
  # this tree can name, so the check answers its own refusal before it builds anything: the release file itself is what
  # this example holds the reading of.
  def releases_fixture(into)
    body = "Everything below is the CHANGELOG's own words for this release. #{copyright}"
    entries = [{ 'tag_name' => 'v1.0.0', 'draft' => true, 'created_at' => '2026-12-10T00:00:00Z', 'body' => body,
                 'assets' => [{ 'name' => 'one-1.0.0.gem', 'digest' => "sha256:#{'1' * 64}" }] }]
    into.join('releases.json').binwrite(JSON.generate(entries))
    into.join('releases.json')
  end

  # A copy of the scripts with one check's stated encoding taken back out, which is the shape each of the three was
  # found in. The whole directory is copied, because a check reads its siblings through `require_relative`.
  def without_encoding(into, name, replacements, index)
    copy = into.join("without-#{index}")
    FileUtils.cp_r(repository.join('script'), copy)
    path = copy.join(name)
    text = path.read(:encoding => Encoding::UTF_8)
    replacements.each { |stated, removed| text = text.gsub(stated, removed) }
    path.write(text)
    copy
  end

  it 'reads the same under the bare C locale as under this suite\'s own, so a check that forgets its encoding fails' do
    Dir.mktmpdir('c-locale') do |temporary|
      into = Pathname.new(temporary)
      readme = readme_tree(into.join('readme'))
      answer = answer_fixture(into)
      run = run_fixture(into)
      releases = releases_fixture(into)

      # Each check, the words that make it read the letters above, the route that used to drop its encoding, and the
      # answer the suite's own locale gives with the encoding in place. readme_versions is held on both files it reads
      # and on the recorded answer, since each is its own read that can drop the encoding.
      cases = [
        { :name => 'readme_versions.rb',
          :arguments => ['--root', readme.to_s, '--published', '0.1.0,0.1.1,0.1.3'],
          :removed => [['path.read(:encoding => Encoding::UTF_8)', 'path.read']],
          :answer => [1, 'names 1.0.0'] },
        { :name => 'readme_versions.rb',
          :arguments => ['--root', readme.to_s, '--published', '0.1.0,0.1.1,0.1.3'],
          :removed => [['version.read(:encoding => Encoding::UTF_8)', 'version.read']],
          :answer => [1, 'names 1.0.0'] },
        { :name => 'readme_versions.rb',
          :arguments => ['--root', readme.to_s, '--published-answer', answer.to_s],
          :removed => [['Pathname.new(file).read(:encoding => Encoding::UTF_8)', 'Pathname.new(file).read']],
          :answer => [1, 'names 1.0.0'] },
        { :name => 'allowed_failures.rb',
          :arguments => [run.to_s],
          :removed => [['File.read(@source, :encoding => Encoding::UTF_8)', 'File.read(@source)']],
          :answer => [1, "hidden: JRuby #{letters} Windows"] },
        { :name => 'allowed_failures.rb',
          :arguments => [],
          :stdin_data => run.binread,
          :removed => [['$stdin.set_encoding(Encoding::UTF_8)', 'nil']],
          :answer => [1, "hidden: JRuby #{letters} Windows"] },
        { :name => 'draft_check.rb',
          :arguments => ['--releases', releases.to_s, '--repo', 'roja/system', '--sha', 'not-a-commit'],
          :removed => [['Pathname.new(releases).read(:encoding => Encoding::UTF_8)', 'Pathname.new(releases).read']],
          :answer => [2, 'is not a commit this tree can name'] }
      ]

      cases.each_with_index do |one, index|
        own = check(one.fetch(:name), one.fetch(:arguments), :stdin_data => one[:stdin_data])
        bare = check(one.fetch(:name), one.fetch(:arguments),
                     :environment => bare_locale, :stdin_data => one[:stdin_data])

        exitstatus, words = one.fetch(:answer)
        expect(own.last).to eq(exitstatus), own.first
        expect(own.first).to include(words)
        expect(own.first).not_to include('invalid byte sequence')
        expect(bare).to eq(own), "#{one.fetch(:name)} answered another way under #{bare_locale.inspect}:\n#{bare.first}"

        dropped = without_encoding(into, one.fetch(:name), one.fetch(:removed), index)
        crippled = check(one.fetch(:name), one.fetch(:arguments),
                         :environment => bare_locale, :stdin_data => one[:stdin_data], :crippled => dropped)

        expect(crippled).not_to eq(own), "#{one.fetch(:name)} still answered the same way with its encoding removed"
      end
    end
  end
end
