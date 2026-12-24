# frozen_string_literal: true

# Writes the text of a GitHub release from the CHANGELOG and the gem that will be attached to it, so the checksum a
# reader verifies is the one they downloaded.
#
#   ruby script/release_notes.rb --gem system-1.0.0.gem > notes.md       # the body to publish
#   ruby script/release_notes.rb --gem system-1.0.0.gem --check notes.md # refuse a body the gem does not back
#
# `--check` takes the file it reads, and a `--check` with no file is refused rather than answered by writing the body:
# a check that opened nothing must not be the thing that exits like a pass.
#
# The CHANGELOG is the only place the changes are written, so the body is read from its newest entry rather than
# restated: a sentence corrected there cannot stay wrong here. The digest comes from the file, never from a report.

require 'digest'
require 'optparse'
require 'pathname'

# The body of one release, read from a CHANGELOG entry and the artefact beside it.
class ReleaseNotes
  # One CHANGELOG entry: `## [1.0.0] - 2026-12-06` and everything up to the next release's heading.
  ENTRY = /^## \[(?<version>[^\]]+)\] - (?<date>\S+)\n.*?(?=^## \[|\z)/m

  # The line that states the digest a reader checks, which is also the line `--check` reads back.
  DIGEST = /sha256 `(?<digest>\h{64})`/

  # @param root [Pathname] the tree the CHANGELOG is read from.
  # @param gem [Pathname, nil] the artefact the release will carry, when the caller has one: a draft check holds a body
  #   to the entry's words alone, and reads the same entry without building the file.
  def initialize(root, gem = nil)
    @root = Pathname.new(root)
    @gem = gem && Pathname.new(gem)
  end

  attr_reader :root, :gem

  def changelog
    File.read(root.join('CHANGELOG.md'), :encoding => Encoding::UTF_8)
  end

  # The newest entry, from its heading to the next one.
  def entry
    @entry ||= changelog[ENTRY].to_s
  end

  def version
    entry[ENTRY, :version]
  end

  def date
    entry[ENTRY, :date]
  end

  # The entry's sections, with the heading it carries: `### Added` and the bullets under it.
  def sections
    entry.sub(/\A##[^\n]*\n+/, '').strip
  end

  def digest
    Digest::SHA256.file(gem).hexdigest
  end

  def bytes
    gem.size
  end

  # The body, as GitHub shows and as a reader verifies it.
  def body
    <<~BODY
      Everything below is the CHANGELOG's own words for this release, so the page and the file cannot disagree.

      #{sections}

      ## The gem

      `#{gem.basename}` is attached to this release: #{bytes} bytes, sha256 `#{digest}`.

      ```sh
      gem install system -v #{version}
      ```
    BODY
  end

  # The first line of the newest entry a body does not carry, and nil when it carries them all.
  #
  # The writer embeds the entry's sections verbatim, so a body whose prose has moved is a body cut before the entry was
  # corrected: on 20 Dec a sentence in the 2.0.0 entry was refuted, the writer answered the corrected entry, and the
  # draft still carried the refuted one. The three figures keep the check the draft check gives them, so a body with an
  # old sentence and correct figures is one fault rather than two. GitHub stores what it normalises to, so the two sides
  # are compared after their line endings are made the same. A line is compared whole, because a shortening of a
  # corrected sentence is a different one.
  #
  # @return [String, nil] the first line of the entry the body lacks, without its indentation.
  def missing(existing)
    carried = lines_of(existing)
    lines_of(sections).reject { |line| line.strip.empty? }.find { |line| !carried.include?(line) }&.strip
  end

  # The lines of a document, with the line ending GitHub stores: a body written on Windows carries the same words.
  def lines_of(document)
    document.to_s.gsub("\r\n", "\n").split("\n", -1)
  end

  # Whether a body states the digest and the version the artefact really has.
  #
  # @return [Array<String>] what is wrong with it, empty when it is publishable.
  def faults(existing)
    stated = existing[DIGEST, :digest]
    faults = []
    faults << "the body states no digest; the gem's is #{digest}" if stated.nil?
    faults << "the body states sha256 #{stated} but the gem is #{digest}" if stated && stated != digest
    faults << "the body does not name version #{version}" unless existing.include?(version)
    faults
  end
end

if $PROGRAM_NAME == __FILE__
  root = Pathname.new(__dir__).join('..').expand_path
  gem = nil
  check = nil

  begin
    OptionParser.new do |parser|
      parser.banner = 'usage: ruby script/release_notes.rb --gem GEM [--check FILE] [--root DIR]'
      parser.on('--gem GEM', 'the artefact the release carries') { |path| gem = path }
      parser.on('--check FILE', 'refuse a body the gem does not back') { |path| check = path }
      parser.on('--root DIR', 'the tree the CHANGELOG is read from') { |dir| root = Pathname.new(dir) }
    end.parse!
  rescue OptionParser::ParseError => e
    warn "release_notes: #{e.message} (--gem GEM, --check FILE, --root DIR)"
    exit 2
  end

  unless ARGV.empty?
    warn "release_notes: #{ARGV.first} is not an option (--gem GEM, --check FILE, --root DIR)"
    exit 2
  end

  abort('release_notes: --gem names the artefact the release carries') if gem.nil?

  notes = ReleaseNotes.new(root, gem)

  if check
    faults = notes.faults(File.read(check, :encoding => Encoding::UTF_8))
    if faults.empty?
      puts "ok: the body states sha256 #{notes.digest} and version #{notes.version}, which the gem is"
    else
      faults.each { |fault| warn "release_notes: #{fault}" }
      exit 1
    end
  else
    print notes.body
  end
end
