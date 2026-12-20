# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# `NOTES.md` is where a maintainer reads the order a release runs in, and it is not one of the files the gem ships, so
# it is the place the procedure can be stated and held during a release freeze. Its checklist named the release check
# and then, two commands later, the push, and neither of the comparisons that stand around that push: the draft release
# held against the tree that built it, and the file RubyGems serves afterwards. A digest that had moved was therefore
# found by measuring after the commit, twice in two nights. This holds the section to the order that answers both, and
# to the two facts a reader cannot get from the commands themselves: that the push is the gem owner's decision, and
# that its undo has a window.
RSpec.describe 'the release procedure in NOTES.md', :slow do
  # The tree the notes belong to, which is also where every path they name is looked for.
  def root
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  def notes
    root.join('NOTES.md').read(:encoding => Encoding::UTF_8)
  end

  # The Releasing section: from its heading to the end of the file, which is where the checklist, the comparisons and
  # the push sit.
  def procedure(text)
    text[/^## Releasing\n(.*)\z/m, 1].to_s
  end

  # Every step and fact the section has to state, each beside the complaint it earns when it does not. An entry is a
  # path or a command to look for, a pattern a fact has to match, or a list of alternatives.
  def required
    [
      ['script/release_check.rb', 'the release check is not named'],
      ['script/draft_check.rb', 'the draft comparison is not named'],
      ['script/readme_links.rb', 'the check on what the shipped README can reach is not named'],
      ['gem push', 'the push is not named'],
      ['gh release download', 'the file pushed is not obtained from the draft'],
      [%w[script/published_gem.rb published.yml], 'the served file is not read'],
      [/owner/i, 'the push is not stated as the owner decision'],
      ['gem yank system -v', 'the undo is not named'],
      ['within the hour', 'the undo names no window'],
      [/silence/i, 'the silent answer is not stated']
    ]
  end

  # Whether the section raises a thing at all, in the shape that thing is written in.
  def states?(section, thing)
    case thing
    when Array then thing.any? { |alternative| section.include?(alternative) }
    when Regexp then section.match?(thing)
    else section.include?(thing)
    end
  end

  # Every complaint the section earns, so that one reading reports all of them rather than the first one it meets.
  def refused(text)
    section = procedure(text)

    required.reject { |thing, _| states?(section, thing) }.map(&:last) +
      misplaced_comparison(section) + absent_paths(section)
  end

  # A comparison the section places after the push, which is a push that has already gone past it.
  def misplaced_comparison(section)
    push = section.index('gem push')
    comparison = section.index('script/draft_check.rb')

    return [] unless push && comparison && comparison > push

    ['the draft comparison comes after the push']
  end

  # The paths the section tells a reader to run that this tree does not carry.
  def absent_paths(section)
    section.scan(%r{(?:script|\.github/workflows)/[\w./-]*\.(?:rb|yml)})
           .uniq
           .reject { |path| root.join(path).exist? }
           .map { |path| "#{path} is named and does not exist" }
  end

  # The build transcript, in the shape `script/build_gem.rb` prints it: the file it wrote, its bytes and the start of
  # its digest.
  def built_line
    /^built: \S*system-(?<version>[0-9.]+)\.gem (?<bytes>\d+) bytes sha256 (?<digest>[0-9a-f]{6})/
  end

  # The steps that name the release being made rather than one already behind it: the tag the draft is compared at, the
  # asset the push is downloaded from, the file pushed, the version served and read back, and the version undone.
  def naming
    [%r{script/draft_check\.rb --tag v(?<version>[0-9.]+)}, /gh release download v(?<version>[0-9.]+)/,
     /gem push system-(?<version>[0-9.]+)\.gem/, /published_gem\.rb --version (?<version>[0-9.]+)/,
     /gem yank system -v (?<version>[0-9.]+)/]
  end

  # Whether this tree's commit can be read at all: the Alpine and FreeBSD jobs run this suite without git, and the
  # container job's checkout belongs to another user, which git refuses to read. A build of a tree with no commit has no
  # figure to hold the transcript to.
  def readable_commit?
    _output, status = Open3.capture2e('git', '-C', root.to_s, 'rev-parse', '--verify', 'HEAD')
    status.success?
  rescue SystemCallError
    false
  end

  # The build of this tree, which is the gem a release of it states.
  def built
    @built ||= Dir.mktmpdir('notes-build') do |into|
      output, status = Open3.capture2e(RbConfig.ruby, root.join('script', 'build_gem.rb').to_s, '--root', root.to_s,
                                       '--output', into)
      raise "build_gem.rb failed:\n#{output}" unless status.success?

      output[built_line, 0] && { 'bytes' => Regexp.last_match[:bytes], 'digest' => Regexp.last_match[:digest] }
    end
  end

  # The transcript and the steps against the tree they sit in. A maintainer recognises a release by the figures the
  # build answers and reads the steps as written, so a transcript naming another file, or a step naming another
  # version, is a first command that fails rather than a paragraph that has aged.
  def figure_complaints(section)
    stated = section.match(built_line)
    return ['the build transcript states no figure'] unless stated

    stated_complaints(stated) + naming.filter_map { |pattern| named_version_complaint(section, pattern) }
  end

  # One complaint for each figure the transcript states that a build of this tree does not answer. The digest is not
  # among them: a gem carries the packaging tool's stamp beside its content, so the same commit built under another
  # RubyGems answers another digest, and this matrix builds it under eight of them. The release's own draft comparison
  # holds the digest, on the one host that pushes.
  def stated_complaints(stated)
    figures = [['version', System::VERSION], ['bytes', built['bytes']]]
    figures.filter_map do |figure, answer|
      next if stated[figure] == answer

      "the transcript states #{stated[figure]} for its #{figure}, where this tree answers #{answer}"
    end
  end

  # The version one step names, against the version this tree carries. A step that names no tag is not read here: the
  # checklist above says whether the section names it at all.
  def named_version_complaint(section, pattern)
    stated = section.match(pattern)
    return nil if stated.nil? || stated[:version] == System::VERSION

    "a step names #{stated[:version]}, where this tree is #{System::VERSION}"
  end

  it 'names the two comparisons, the push between them and the undo, in the order a release runs them' do
    expect(refused(notes)).to be_empty
  end

  it 'states the gem this tree builds, and names this version in the steps that make the release' do
    skip 'this tree has no commit this host can read, and this build reads a commit' unless readable_commit?

    expect(figure_complaints(procedure(notes))).to be_empty
  end

  it 'refuses a transcript whose figures the tree does not build' do
    skip 'this tree has no commit this host can read, and this build reads a commit' unless readable_commit?

    edited = notes.sub(/^built: .*$/, 'built: pkg/system-1.0.0.gem 29184 bytes sha256 deedab1…')

    complaints = figure_complaints(procedure(edited))

    expect(complaints).to include(a_string_matching(/29184 for its bytes/))
    expect(complaints).to include(a_string_matching(/1\.0\.0 for its version/))
  end

  it 'refuses a section that drops the draft comparison, and says which comparison went' do
    edited = notes.gsub(%r{^.*script/draft_check\.rb.*\n}, '')

    expect(refused(edited)).to include('the draft comparison is not named')
  end

  it 'refuses a section that compares the draft only after the push' do
    edited = notes.gsub('script/draft_check.rb', 'the draft check')
    edited = edited.sub(/^## Releasing.*\z/m) { |section| "#{section}\n$ ruby script/draft_check.rb\n" }

    expect(refused(edited)).to include('the draft comparison comes after the push')
  end

  it 'refuses a section that pushes a file it never obtains' do
    edited = notes.gsub(/^.*gh release download.*\n/, '')

    expect(refused(edited)).to include('the file pushed is not obtained from the draft')
  end

  it 'refuses a section that names the undo nowhere, and one that gives it no window' do
    expect(refused(notes.gsub(/^.*gem yank.*\n/, ''))).to include('the undo is not named')
    expect(refused(notes.sub('within the hour', 'at some point'))).to include('the undo names no window')
  end

  it 'refuses a section that hands the push to a maintainer rather than to the owner' do
    expect(refused(notes.gsub(/owner/i, 'maintainer'))).to include('the push is not stated as the owner decision')
  end

  it 'refuses a section that drops the check on what the shipped README can reach' do
    edited = notes.gsub(%r{^.*script/readme_links\.rb.*\n}, '')

    expect(refused(edited)).to include('the check on what the shipped README can reach is not named')
  end

  it 'refuses a section that names a check this tree does not carry' do
    edited = notes.gsub('script/published_gem.rb', 'script/served_gem.rb')

    expect(refused(edited)).to include('script/served_gem.rb is named and does not exist')
  end
end
