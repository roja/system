# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require_relative '../../script/release_notes'

# The release body is the one thing a reader checks the download against, and it was wrong once already: it stated a
# digest the attached file no longer had. So the writer is fed a release whose digest is known here, and the check is
# fed three bodies: the one it wrote, one naming another digest, and one naming none.
RSpec.describe ReleaseNotes, :slow do
  # A tree with one CHANGELOG entry, and an artefact whose bytes are chosen here.
  def release(dir, bytes = 'a gem')
    File.write(File.join(dir, 'CHANGELOG.md'), <<~CHANGELOG)
      # Changelog

      ## [1.0.0] - 2026-12-07

      The first supported release.

      ### Added

      - `System::Filesystem.mounts`, every mount point with its size.

      ## [0.1.3] - 2012-11-20

      The last release before this one.
    CHANGELOG
    File.write(File.join(dir, 'system-1.0.0.gem'), bytes)

    described_class.new(dir, File.join(dir, 'system-1.0.0.gem'))
  end

  it 'writes the body from the CHANGELOG entry, and states the digest the artefact really has' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)

      expect(notes.version).to eq('1.0.0')
      expect(notes.body).to include("the CHANGELOG's own words for this release")
      expect(notes.body).to include('`System::Filesystem.mounts`, every mount point with its size.')
      expect(notes.body).to include(notes.digest)
      expect(notes.body).to include('gem install system -v 1.0.0')
    end
  end

  it 'answers for the newest entry only, so an older release is not republished' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)

      expect(notes.body).not_to include('The last release before this one.')
      expect(notes.body).to include('The first supported release.')
    end
  end

  it 'accepts a body that states the digest and the version the artefact has' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)

      expect(notes.faults(notes.body)).to be_empty
    end
  end

  # The failure that reached a draft release: a body stating the digest of a gem that had since been replaced.
  it 'refuses a body whose digest is not the artefact it would carry, and names both' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)
      stale = Plant.plant(notes.body, notes.digest, '0' * 64)

      faults = notes.faults(stale)

      expect(faults.join).to include('0' * 64).and include(notes.digest)
    end
  end

  it 'refuses a body that states no digest at all' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)

      expect(notes.faults("`system` 1.0.0 is out.\n").join).to include('states no digest')
    end
  end

  # Every other example here compares the writer with itself or the checker with itself, so a writer reading any file
  # but the artefact answers a digest that verifies nothing and nothing notices. The answer is pinned to known bytes.
  it "states the digest of the artefact's own bytes, to a known answer" do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir, 'a gem')

      expect(notes.digest).to eq(Digest::SHA256.hexdigest('a gem'))
    end
  end

  # The entry's words reach the body verbatim, so the check reads them back: a body cut before the entry was corrected
  # carries the old sentence and names it.
  it 'names the first line of the entry a body lacks, and passes the body the writer wrote' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)
      stale = notes.body.sub('every mount point', 'every mount point and its type')

      expect(notes.missing(notes.body)).to be_nil
      expect(notes.missing(stale)).to eq('- `System::Filesystem.mounts`, every mount point with its size.')
    end
  end

  # GitHub stores what it normalises to, so a body written with Windows line endings carries the same words.
  it 'passes a body whose line endings are the ones GitHub stores' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)

      expect(notes.missing(notes.body.gsub("\n", "\r\n"))).to be_nil
    end
  end

  # A body whose digest is right and which never names the release is the one a reader cannot install from, and no
  # other example feeds it.
  it 'refuses a body that names no version, even when the digest is right' do
    Dir.mktmpdir('release-notes') do |dir|
      notes = release(dir)

      faults = notes.faults("sha256 `#{notes.digest}` is right and nothing else is stated.\n")

      expect(faults.join).to include('does not name version 1.0.0')
    end
  end
end

# The command line is where this fault was met rather than argued: `--check` with the body file left off opened no file,
# wrote one instead and exited 0, so a caller read a pass from a check that had checked nothing. These examples drive
# that command line, the omission and the pass it must still give.
RSpec.describe 'the release notes command', :slow do
  def script
    Pathname.new(__dir__).join('..', '..', 'script', 'release_notes.rb').expand_path.to_s
  end

  def run(*arguments)
    Open3.capture2e(RbConfig.ruby, script, *arguments)
  end

  # A tree with one CHANGELOG entry and the artefact beside it, and the arguments that name both.
  def tree(dir)
    File.write(File.join(dir, 'CHANGELOG.md'), <<~CHANGELOG)
      # Changelog

      ## [1.0.0] - 2026-12-07

      The first supported release.
    CHANGELOG
    File.write(File.join(dir, 'system-1.0.0.gem'), 'a gem')
    ['--root', dir, '--gem', File.join(dir, 'system-1.0.0.gem')]
  end

  it 'refuses --check with no body file rather than writing one and passing' do
    Dir.mktmpdir('release-notes') do |dir|
      output, status = run(*tree(dir), '--check')

      expect(status.exitstatus).to eq(2)
      expect(output).to include('--check')
      expect(output).not_to include('words for this release')
    end
  end

  # The two examples around this one drive the ends of the command, so the refusal between them was asserted only on the
  # object and the line a caller reads when the body is wrong could be deleted with every example still green. This one
  # hands the command a body naming another file's digest, which is the fault that reached a draft release.
  it 'refuses a body naming another digest, from the command line, rather than exiting like a pass' do
    Dir.mktmpdir('release-notes') do |dir|
      arguments = tree(dir)
      body, = run(*arguments)
      stale = Plant.plant(body, Digest::SHA256.hexdigest('a gem'), '0' * 64)
      File.write(File.join(dir, 'notes.md'), stale)

      output, status = run(*arguments, '--check', File.join(dir, 'notes.md'))

      expect(status.exitstatus).to eq(1)
      expect(output).to include('0' * 64).and include(Digest::SHA256.hexdigest('a gem'))
    end
  end

  it 'passes the body it wrote itself, so the refusal cannot be met by refusing everything' do
    Dir.mktmpdir('release-notes') do |dir|
      body, written = run(*tree(dir))
      expect(written.exitstatus).to eq(0)
      File.write(File.join(dir, 'notes.md'), body)

      output, status = run(*tree(dir), '--check', File.join(dir, 'notes.md'))

      expect(status.exitstatus).to eq(0)
      expect(output).to include('ok: the body states sha256')
    end
  end
end
