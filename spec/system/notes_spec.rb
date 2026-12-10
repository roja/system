# frozen_string_literal: true

require 'spec_helper'
require 'pathname'

# `NOTES.md` is where a maintainer reads the order a release runs in, and it is not one of the files the gem ships, so
# it is the place the procedure can be stated and held during a release freeze. Its checklist named the release check
# and then, two commands later, the push, and neither of the comparisons that stand around that push: the draft release
# held against the tree that built it, and the file RubyGems serves afterwards. A digest that had moved was therefore
# found by measuring after the commit, twice in two nights. This holds the section to the order that answers both, and
# to the two facts a reader cannot get from the commands themselves: that the push is the gem owner's decision, and
# that its undo has a window.
RSpec.describe 'the release procedure in NOTES.md' do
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

  it 'names the two comparisons, the push between them and the undo, in the order a release runs them' do
    expect(refused(notes)).to be_empty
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

  it 'refuses a section that names a check this tree does not carry' do
    edited = notes.gsub('script/published_gem.rb', 'script/served_gem.rb')

    expect(refused(edited)).to include('script/served_gem.rb is named and does not exist')
  end
end
