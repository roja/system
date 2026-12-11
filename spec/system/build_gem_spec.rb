# frozen_string_literal: true

require 'spec_helper'
require 'digest'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# The file a release states is the gem a tree builds, and a tree has one digest: `spec/system/draft_check_spec.rb` holds
# the comparison, and this holds the build it compares against. It was found by building one commit twice, in a worktree
# and in a plain clone, and getting a digest from each: RubyGems stamps every entry with the mode the file carries on
# disk, git records only whether a file is executable, and the read and write bits of a working copy are its umask's. So
# the build takes the mode from the commit rather than from the copy, and this is the example it has to keep, in the two
# directories that disagreed.
RSpec.describe 'the build a release uses' do
  # Every side of this build is read with git, which the Alpine and FreeBSD jobs run this suite without.
  before do
    skip 'this host has no git command, and this build reads a commit' unless git?
  end

  def script
    Pathname.new(__dir__).join('..', '..', 'script', 'build_gem.rb').expand_path.to_s
  end

  # The build, run the way the release notes state it: a child, given a tree and a directory to write the gem in.
  def build(root, into)
    Open3.capture2e(RbConfig.ruby, script, '--root', root.to_s, '--output', into.to_s)
  end

  def git?
    _output, status = Open3.capture2e('git', '--version')
    status.success?
  rescue SystemCallError
    false
  end

  def git(root, *arguments)
    output, status = Open3.capture2e('git', *arguments, :chdir => root.to_s)
    raise "git #{arguments.first} failed:\n#{output}" unless status.success?

    output
  end

  # A repository holding one library file, committed, which is the tree each directory below is a copy of. The modes are
  # written down rather than inherited, so the fixture is one tree on a host whose umask is not this one's.
  def repository(dir)
    root = Pathname.new(dir).join('repository')
    root.join('lib').mkpath
    root.join('lib', 'one.rb').binwrite("module One\nend\n")
    root.join('one.gemspec').binwrite(specification)
    File.chmod(0o644, root.join('lib', 'one.rb'), root.join('one.gemspec'))
    git(root, 'init', '--quiet')
    git(root, 'add', '--all')
    git(root, '-c', 'user.email=an@example', '-c', 'user.name=an example', 'commit', '--quiet', '-m', 'a tree')
    root
  end

  def specification
    <<~SPEC
      Gem::Specification.new do |s|
        s.name = 'one'
        s.version = '1.0.0'
        s.summary = 'a tree for the build a release uses'
        s.authors = ['an example']
        s.files = ['lib/one.rb']
        s.license = 'MIT'
      end
    SPEC
  end

  # The file a build wrote, found rather than constructed, since the name is the gemspec's to state.
  def built(into)
    files = into.children.select { |child| child.extname == '.gem' }
    expect(files.map { |file| file.basename.to_s }).to eq(['one-1.0.0.gem'])
    Digest::SHA256.file(files.first).hexdigest
  end

  # One commit, in the two directories that disagreed: a worktree, whose file is as the commit records it, and a plain
  # clone whose library file is readable by its owner alone, which is what the editor that wrote it left behind and what
  # a checkout under `umask 077` leaves too. A digest is the release's whole assertion, so the two are held against each
  # other rather than against a figure this example would have to be edited to keep.
  it 'gives one digest for one commit, in a worktree and in a clone whose file only its owner can read' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)
      worktree = dir.join('worktree')
      clone = dir.join('clone')
      git(root, 'worktree', 'add', '--detach', worktree.to_s, 'HEAD')
      git(dir, 'clone', '--quiet', root.to_s, clone.to_s)
      File.chmod(0o600, clone.join('lib', 'one.rb'))

      one = build(worktree, dir.join('worktree-out'))
      other = build(clone, dir.join('clone-out'))

      # Both sides in one expectation, so a build that refused prints its own lines rather than a bare number.
      expect([one[1].exitstatus, other[1].exitstatus]).to eq([0, 0])
      digest = built(dir.join('worktree-out'))
      expect(digest).to eq(built(dir.join('clone-out')))

      # The line a release copies into its body is the file's own digest, so the figure a person reads there and the
      # figure the draft is held against are one reading of the file rather than two.
      expect(one[0]).to include(digest)
    end
  end

  # A gem carries the version of the RubyGems that built it in its metadata, so that version is the one figure that
  # says which tool answered the digest beside it: the same commit built under another RubyGems answers another digest,
  # and a maintainer holding their own build against a release reads the two stamps rather than two numbers. The stamp
  # is printed beside the digest, so it is read from a build rather than asked of whoever runs the release.
  it 'states the RubyGems version that packaged the file, beside the digest it prints' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)

      output, status = build(root, dir.join('out'))

      expect(status.exitstatus).to eq(0), output
      expect(output).to match(/sha256 \h{64} RubyGems \d+\.\d+\.\d+/)
    end
  end

  # A tree with no commit in it has no modes to build from, and the copy's own are the ones that move a digest. So the
  # build refuses and says which tree it could not read, rather than answering with a file whose digest depends on the
  # umask of whoever unpacked the tree.
  it 'refuses a tree that is no repository, naming it, rather than stamping the copy it finds' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      tree = dir.join('unpacked')
      tree.mkpath
      tree.join('lib').mkpath
      tree.join('lib', 'one.rb').write("module One\nend\n")
      tree.join('one.gemspec').write(specification)

      output, status = build(tree, dir.join('out'))

      expect(status.exitstatus).to eq(2)
      expect(output).to include(tree.to_s).and include('no commit')
    end
  end

  # The tree as a committed one, since this build reads the commit rather than the copy.
  def commit(root, message)
    git(root, 'add', '--all')
    git(root, '-c', 'user.email=an@example', '-c', 'user.name=an example', 'commit', '--quiet', '-m', message)
  end

  # Every figure a release states comes from this build, and it refuses a tree it cannot name. Those refusals were
  # driven by nothing: `script/size_check.rb` refuses these three trees before this build is reached, so no failure had
  # come through the build's own guard, and each of the three could be deleted with the suite green.
  it 'refuses a tree holding no gemspec, naming the tree, rather than building nothing' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)
      root.join('one.gemspec').delete
      commit(root, 'a tree with no gemspec')

      output, status = build(root, dir.join('out'))

      expect(status.exitstatus).to eq(2)
      expect(output).to include(root.to_s).and include('holds no gemspec')
    end
  end

  # Two gemspecs name two gems, and the build answers whichever the glob returns first unless it refuses, so the digest
  # a release states would be one of a tree nobody chose.
  it 'refuses a tree holding two gemspecs, rather than building the first the glob returns' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)
      root.join('two.gemspec').write(specification.sub("s.name = 'one'", "s.name = 'two'"))
      commit(root, 'two gemspecs')

      output, status = build(root, dir.join('out'))

      expect(status.exitstatus).to eq(2)
      expect(output).to include(root.to_s).and include('holds 2 gemspecs')
    end
  end

  # A gemspec that will not build is the fault this build meets most often, since it runs RubyGems' own judgement on a
  # specification rather than its own.
  it 'refuses a tree whose gemspec will not build, naming the tree and what the build said' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)
      root.join('one.gemspec').write("raise 'this tree has no specification'\n")
      commit(root, 'a gemspec that raises')

      output, status = build(root, dir.join('out'))

      expect(status.exitstatus).to eq(2)
      expect(output).to include(root.to_s).and include('did not build')
    end
  end
end
