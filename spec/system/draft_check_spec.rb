# frozen_string_literal: true

require 'spec_helper'
require 'digest'
require 'json'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'rubygems/package'
require 'tmpdir'
require 'yaml'
require 'zlib'

# Two readings in two nights were caught by a person measuring after the fact rather than by a check: on 8 Dec a
# `--check` that opened no file exited 0, and on 9 Dec a docs commit moved the digest of the gem a draft carried while
# leaving its byte count alone. This is the check that would have found the second, so it is fed a draft that agrees
# with its tree and then each of the three disagreements a person has had to find by hand.
RSpec.describe 'the draft check', :slow do
  # Both the fixture and the check read a commit with git, which the Alpine and FreeBSD jobs run this suite without. On
  # such a host there is no commit to hold anything against, and the check says so rather than answering: it exits 2.
  before do
    skip 'this host has no git command, and every side of this check is read from a commit' unless git?
  end

  def script
    Pathname.new(__dir__).join('..', '..', 'script', 'draft_check.rb').expand_path.to_s
  end

  def run(*arguments)
    Open3.capture2e(RbConfig.ruby, script, *arguments)
  end

  def git?
    _output, status = Open3.capture2e('git', '--version')
    status.success?
  rescue SystemCallError
    false
  end

  # A committed tree holding one library file, and the gem that tree builds. The digest and the byte count the draft
  # will state come from RubyGems' own build of it, never from the check being examined, so an example that agrees with
  # the check is agreeing with a build rather than with the thing on trial.
  def tree(dir)
    root = Pathname.new(dir).join('tree')
    files(root)
    git(root, 'init', '--quiet')

    gem = root.join('one-1.0.0.gem')
    build(root)
    { :root => root, :sha => commit(root, 'a tree'), :gem => gem, :digest => Digest::SHA256.file(gem).hexdigest,
      :bytes => gem.size }
  end

  # The newest CHANGELOG entry the fixture tree carries, which the release writer embeds in the body it writes. A body
  # is held to these words as well as to its figures, so every body an example builds carries them: the examples below
  # are testing the fault each was written for, not a missing entry.
  def sections
    <<~ENTRY
      The first supported release.

      ### Added

      - `System::Filesystem.mounts` answers every mount point with its size.
    ENTRY
  end

  # The files the fixture holds, written as bytes and marked as no text at all, because a gem carries their bytes: a
  # host that turns every newline into two on the way out of git, or a write that does so, would build one set of bytes
  # here and the check another from the same commit.
  def files(root)
    root.join('lib').mkpath
    root.join('lib', 'one.rb').binwrite("module One\nend\n")
    root.join('one.gemspec').binwrite(specification)
    root.join('.gitattributes').binwrite("* -text\n")
    root.join('CHANGELOG.md').binwrite("# Changelog\n\n## [1.0.0] - 2026-12-07\n\n#{sections}")
  end

  # The specification the fixture builds from: one library file, so a build takes a second and there is little to read.
  def specification
    <<~SPEC
      Gem::Specification.new do |s|
        s.name = 'one'
        s.version = '1.0.0'
        s.summary = 'a tree for the draft check to build'
        s.authors = ['an example']
        s.files = ['lib/one.rb']
        s.license = 'MIT'
      end
    SPEC
  end

  def git(root, *arguments)
    output, status = Open3.capture2e('git', *arguments, :chdir => root.to_s)
    raise "git #{arguments.first} failed:\n#{output}" unless status.success?

    output
  end

  # Commit what the tree holds now, and answer the commit it made: the check builds a commit, so a tree an example
  # breaks has to be broken in one.
  def commit(root, message)
    git(root, 'add', '--all')
    git(root, '-c', 'user.email=an@example', '-c', 'user.name=an example', 'commit', '--quiet', '-m', message)
    git(root, 'rev-parse', 'HEAD').strip
  end

  # The build the check will also run, at the epoch RubyGems stamps by default, so the two are the same bytes.
  #
  # The file modes are written down rather than inherited: a gem stores the mode of every file it carries, so a host
  # whose umask leaves the group write bit set would build one set of bytes here and the check would build another from
  # the same commit. The container job runs as root with a umask of 000, which is how this was found.
  def build(root)
    File.chmod(0o644, root.join('lib', 'one.rb'), root.join('one.gemspec'))
    Open3.capture2e({ 'SOURCE_DATE_EPOCH' => '315619200' }, RbConfig.ruby,
                    '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)', '--', 'build', 'one.gemspec',
                    :chdir => root.to_s)
  end

  # A copy of the built gem whose metadata states another `rubygems_version`, which is what a build under another
  # RubyGems writes. That version lives in the file rather than in the spec, and some RubyGems versions write their own
  # back even where the packaging check is skipped, so the copy is made here: a build on this host is no way to make
  # another tool's file, and this example has to say the same thing on every Ruby the matrix runs.
  def restamped(fixture, dir, version)
    file = Pathname.new(dir).join('restamped', 'one-1.0.0.gem')
    file.dirname.mkpath
    File.open(fixture[:gem].to_s, 'rb') do |built|
      File.open(file.to_s, 'wb') do |copy|
        Gem::Package::TarWriter.new(copy) do |written|
          Gem::Package::TarReader.new(built) { |gem| restamp_entries(written, gem, version) }
        end
      end
    end
    file
  end

  # Every entry of the gem, in the order a gem holds them: the metadata restamped, the checksums that follow it taken
  # again from the bytes the copy writes, and the content unchanged.
  def restamp_entries(written, gem, version)
    metadata = nil
    gem.each do |entry|
      bytes = entry.read
      if entry.full_name == 'metadata.gz'
        metadata = bytes = restamped_metadata(bytes, version)
      elsif entry.full_name == 'checksums.yaml.gz'
        bytes = reconciled(bytes, metadata)
      end
      written.add_file_simple(entry.full_name, entry.header.mode, bytes.bytesize) { |io| io.write(bytes) }
    end
  end

  # The metadata of a gem, with another packaging version stamped in it.
  def restamped_metadata(bytes, version)
    Zlib.gzip(Zlib.gunzip(bytes).sub(/^rubygems_version: .*$/, "rubygems_version: #{version}"))
  end

  # The checksums a gem states for its own entries, with the metadata's taken again from the bytes just written: a
  # stamp moved on its own is a file RubyGems' own reader refuses to open, and a fixture it cannot read would fail this
  # example for the wrong reason.
  def reconciled(bytes, metadata)
    sums = YAML.safe_load(Zlib.gunzip(bytes))
    sums.each { |algorithm, digests| digests['metadata.gz'] = Digest.const_get(algorithm).hexdigest(metadata) }
    Zlib.gzip(YAML.dump(sums))
  end

  # The body the release writer produces, in the shape it produces it, stating the entry's own words and the figures an
  # example chooses.
  def body(fixture, digest: nil, version: '1.0.0', words: sections)
    sum = digest || fixture[:digest]
    "Everything below is the CHANGELOG's own words for this release, so the page and the file cannot disagree.\n\n" \
      "#{words}\n" \
      "`one-1.0.0.gem` is attached to this release: #{fixture[:bytes]} bytes, sha256 `#{sum}`.\n\n" \
      "gem install system -v #{version}\n"
  end

  # One release as the API answers it, before it is written down: its tag, whether it is still a draft, the commit it
  # names, what its body states, when it was cut and the file beside it.
  def entry(fixture, **stated)
    assets = stated.delete(:assets) || [{ 'name' => 'one-1.0.0.gem', 'size' => fixture[:bytes],
                                          'digest' => "sha256:#{fixture[:digest]}" }]
    { 'tag_name' => stated.fetch(:tag, 'v1.0.0'), 'draft' => stated.fetch(:draft, true),
      'target_commitish' => fixture[:sha], 'body' => stated.fetch(:body),
      'created_at' => stated.fetch(:created_at, '2026-12-10T00:00:00Z'), 'assets' => assets }
  end

  # The draft release GitHub would answer for this tree, written where the check can read it as though it had asked.
  def release(dir, fixture, body:, assets: nil)
    path = Pathname.new(dir).join('release.json')
    path.write(JSON.generate(entry(fixture, :body => body, :assets => assets)))
    path
  end

  # Every release the repository carries, written the same way, which is how a fault is shown to the route that chooses
  # one of them: `--release` hands over a release already chosen, and this hands over the room it was chosen from.
  def releases(dir, entries)
    path = Pathname.new(dir).join('releases.json')
    path.write(JSON.generate(entries))
    path
  end

  # A gem stores the mode of every file it carries, so a build whose extraction let the ambient umask through answered
  # with other bytes on the root container's host than on the ubuntu one, and nine jobs failed on it. The mode is taken
  # from the commit now, and this example is the fault it was found by.
  it 'builds the same bytes whatever the ambient umask leaves behind, and so still passes' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => body(fixture))
      previous = File.umask(0o000)

      begin
        output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)
      ensure
        File.umask(previous)
      end

      # Both sides in one expectation, so a host that disagrees prints the check's own lines rather than a bare number.
      expect([status.exitstatus, output]).to eq([0, ''])
    end
  end

  it 'passes in silence when the draft, its asset and the tree agree' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => body(fixture))

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      # Both sides in one expectation, so a host that disagrees prints the check's own lines rather than a bare number.
      expect([status.exitstatus, output]).to eq([0, ''])
    end
  end

  # The fault of 9 Dec: a commit touches a file the gem ships after the draft was cut, so the draft is internally
  # consistent, its body still naming the digest of the tree it was cut at, and no longer describes this tree. The
  # draft's own target is the older commit, which is why a check that took the draft's word for the tree would pass.
  it 'refuses a draft cut before a later commit to a shipped file, and names both digests' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => body(fixture))
      cut = fixture[:digest]

      fixture[:root].join('lib', 'one.rb').write("module One\n  # one more line\nend\n")
      commit(fixture[:root], 'a change to a shipped file')

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(1)
      expect(output).to include(cut).and include('but the tree builds')
    end
  end

  it 'refuses a body naming a version the tree does not build, and names both' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => body(fixture, :version => '0.1.3'))

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(1)
      expect(output).to include('0.1.3').and include('1.0.0')
    end
  end

  # A sentence corrected in the newest entry after the draft was cut: the writer answers the corrected body, the draft
  # still carries the sentence before the correction, and its three figures are right on both sides. The figures alone
  # cannot see this, so the body is held to the entry's own words and the line it lacks is named.
  it 'refuses a body carrying the sentence before a corrected entry, and names the line the body lacks' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => body(fixture))

      corrected = sections.sub('answers every mount point', 'answers every mounted filesystem')
      fixture[:root].join('CHANGELOG.md').write("# Changelog\n\n## [1.0.0] - 2026-12-07\n\n#{corrected}")
      commit(fixture[:root], 'correct the entry')

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include('answers every mounted filesystem')
      expect(output).not_to include('but the tree builds')

      # The same fixture with the body carrying the corrected entry's words passes.
      path = release(dir, fixture, :body => body(fixture, :words => corrected))
      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect([status.exitstatus, output]).to eq([0, ''])
    end
  end

  # GitHub stores what it normalises to, so a body written with Windows line endings carries the entry's words.
  it 'passes a body differing from the entry only in line endings' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => body(fixture).gsub("\n", "\r\n"))

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect([status.exitstatus, output]).to eq([0, ''])
    end
  end

  # The body builder states all three figures, so a body stating none of them is the one presentation no example made:
  # the check read it as agreeing with the tree.
  it 'refuses a body stating none of the three figures, and names the one it reads first' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => "#{sections}\nOne is out. See the release page.\n")

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(1)
      expect(output).to include('the body states no').and include('the tree builds')
    end
  end

  # The same fault the other way round, which no other check reads: the body corrected and the attached file not.
  it 'refuses an asset GitHub carries that the tree does not build, and names both' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      stale = [{ 'name' => 'one-1.0.0.gem', 'size' => fixture[:bytes], 'digest' => "sha256:#{'1' * 64}" }]
      path = release(dir, fixture, :body => body(fixture), :assets => stale)

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(1)
      expect(output).to include('1' * 64).and include(fixture[:digest])
    end
  end

  # One commit, one set of shipped files, and a digest per packaging tool: RubyGems writes its own version into the
  # metadata of every gem it builds, so a maintainer on another Ruby who rebuilds and reports a mismatch is reporting
  # their tool, and a refusal naming two digests alone reads as a wrong asset. The file the draft carries is named
  # here, which is how the stamp on that side is read, so the refusal can say which tool answered for which file.
  it 'names the packaging version that stamped each side, rather than reading another tool as a wrong asset' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      other = restamped(fixture, dir, '3.1.0')
      assets = [{ 'name' => 'one-1.0.0.gem', 'size' => other.size,
                  'digest' => "sha256:#{Digest::SHA256.file(other).hexdigest}" }]
      path = release(dir, fixture, :body => body(fixture), :assets => assets)

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s, '--gem-file', other.to_s)

      expect(status.exitstatus).to eq(1)
      expect(output).to include('RubyGems 3.1.0').and include("RubyGems #{Gem::VERSION}")
    end
  end

  it 'exits 2 for a draft carrying no asset, rather than passing what it did not read' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = release(dir, fixture, :body => body(fixture), :assets => [])

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(2)
      expect(output).to include('asset')
    end
  end

  it 'exits 2 for a tree that will not build, rather than comparing with nothing' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      fixture[:root].join('one.gemspec').delete
      fixture[:sha] = commit(fixture[:root], 'remove the gemspec')
      path = release(dir, fixture, :body => body(fixture))

      output, status = run('--release', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(2)
      expect(output).to include('no gemspec')
    end
  end

  # The route `draft.yml` runs asks GitHub for the releases a repository carries and chooses one, and nothing stated
  # that choice: the newest draft is the one a publish would carry, a published release is not a draft at all, and an
  # older draft states the figures of the tree it was cut from. Each of the other two fails this example by name, so a
  # choice that went to either of them is not a silent pass.
  it 'reads the newest draft out of the releases the repository carries, not a published release or an older draft' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = releases(dir, [
                        entry(fixture, :tag => 'v0.9.0', :draft => false, :created_at => '2026-12-11T00:00:00Z',
                                       :body => body(fixture, :digest => '0' * 64)),
                        entry(fixture, :tag => 'v0.1.0', :created_at => '2026-12-01T00:00:00Z',
                                       :body => body(fixture, :digest => '1' * 64)),
                        entry(fixture, :tag => 'v1.0.0', :body => body(fixture))
                      ])

      output, status = run('--releases', path.to_s, '--root', fixture[:root].to_s)

      expect([status.exitstatus, output]).to eq([0, ''])
    end
  end

  # A tag names the one draft a caller means, which is how the workflow asks for a draft that is not the newest.
  it 'reads the draft the tag names, and names the figures that disagree when that draft is behind the tree' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = releases(dir, [
                        entry(fixture, :tag => 'v0.1.0', :created_at => '2026-12-01T00:00:00Z',
                                       :body => body(fixture, :digest => '1' * 64)),
                        entry(fixture, :tag => 'v1.0.0', :body => body(fixture))
                      ])

      output, status = run('--releases', path.to_s, '--tag', 'v1.0.0', '--root', fixture[:root].to_s)
      expect([status.exitstatus, output]).to eq([0, ''])

      output, status = run('--releases', path.to_s, '--tag', 'v0.1.0', '--root', fixture[:root].to_s)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include('1' * 64).and include(fixture[:digest])
    end
  end

  it 'exits 2 for a tag no draft carries, rather than holding the newest one against the tree' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = releases(dir, [entry(fixture, :body => body(fixture))])

      output, status = run('--releases', path.to_s, '--tag', 'v9.9.9', '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(2)
      expect(output).to include('no draft release tagged v9.9.9')
    end
  end

  # A command that failed, or an API that answered about something else, gives a body that is not the room to choose
  # from: read as one, a pair answers nil for its tag and the comparison dies there instead of the check refusing.
  it 'exits 2 for an answer that is no list of releases, naming what came back' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)
      path = Pathname.new(dir).join('releases.json')
      path.write(JSON.generate({ 'message' => 'Not Found' }))

      output, status = run('--releases', path.to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(2)
      expect(output).to include('not a list of releases')
      expect(output).not_to include('NoMethodError')
    end
  end

  it 'exits 2 for a releases file it cannot read, naming the file' do
    Dir.mktmpdir('draft-check') do |dir|
      fixture = tree(dir)

      output, status = run('--releases', Pathname.new(dir).join('nosuch.json').to_s, '--root', fixture[:root].to_s)

      expect(status.exitstatus).to eq(2)
      expect(output).to include('nosuch.json')
    end
  end

  # An option nobody states was refused, and an argument that is not an option was not: `parse!` leaves it in `ARGV` and
  # the check answered about the newest draft, silently and with 0, which is the answer it gives when a draft agrees. A
  # caller who mistyped `--tga` therefore got a pass for a draft they never named.
  it 'refuses an argument that is not one of its options, rather than reading the newest draft and exiting 0' do
    output, status = run('/nonexistent-arg')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('draft_check: /nonexistent-arg is not an option ' \
                              '(--repo, --tag, --sha, --release, --releases, --gem-file, --root)')
    expect(output).not_to eq('')
  end

  # The refusal must not swallow the banner: `--help` ends the parse inside `OptionParser`, before anything reads
  # `ARGV`.
  it 'still prints its usage for --help' do
    output, status = run('--help')

    expect(status).to be_success, output
    expect(output).to include('usage: ruby script/draft_check.rb')
  end
end
