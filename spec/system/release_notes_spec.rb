# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require_relative '../../script/release_notes'

# The release body is the one thing a reader checks the download against, and it was wrong once already: it stated a
# digest the attached file no longer had. So the writer is fed a release whose digest is known here, and the check is
# fed three bodies: the one it wrote, one naming another digest, and one naming none.
RSpec.describe ReleaseNotes do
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
      stale = notes.body.sub(notes.digest, '0' * 64)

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
end
