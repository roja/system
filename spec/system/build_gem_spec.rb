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
RSpec.describe 'the build a release uses', :slow do
  # Every side of this build is read with git, which the Alpine and FreeBSD jobs run this suite without.
  before do
    skip 'this host has no git command, and this build reads a commit' unless git?
  end

  def script
    Pathname.new(__dir__).join('..', '..', 'script', 'build_gem.rb').expand_path.to_s
  end

  # The build, run the way the release notes state it: a child, given a tree and a directory to write the gem in, and
  # whatever else a person typed after them.
  def build(root, into, *extra)
    Open3.capture2e(RbConfig.ruby, script, '--root', root.to_s, '--output', into.to_s, *extra)
  end

  def git?
    _output, status = Open3.capture2e('git', '--version')
    status.success?
  rescue SystemCallError
    false
  end

  # The build itself, for the two refusals no real tree can present. Loaded once, because a second load redefines the
  # constants the file carries and Ruby says so on every run after it.
  def build_class
    load script unless defined?(BuiltGem)
    BuiltGem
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
    # git tidies a repository in the background after a commit, writing inside `.git` while the example that made it is
    # still running, and the example then removes the tree it made: a file being written to is the one the removal
    # raises on, which failed one macOS job in twenty-five. A fixture that deletes its own tree has no reason to let
    # git maintain it.
    git(root, 'config', 'gc.auto', '0')
    git(root, 'config', 'maintenance.auto', 'false')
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
      root.join('two.gemspec').write(Plant.plant(specification, "s.name = 'one'", "s.name = 'two'"))
      commit(root, 'two gemspecs')

      output, status = build(root, dir.join('out'))

      expect(status.exitstatus).to eq(2)
      expect(output).to include(root.to_s).and include('holds 2 gemspecs')
    end
  end

  # A person's own run is the half nothing tested: the arguments are a `case` whose `else` is the only refusal here a
  # command line can reach, and deleted, a typo is passed over and the build runs from the tree it defaults to, so a
  # person's `--outpt` answers about this checkout rather than about the tree they named.
  it 'refuses an option it does not take, naming it, rather than building the tree it defaults to' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)

      output, status = build(root, dir.join('out'), '--outpt', dir.join('out').to_s)

      expect(status.exitstatus).to eq(2)
      expect(output).to include('--outpt').and include('is not an option')
    end
  end

  # The commit is read with git, and a sha the tree does not hold is a command that fails rather than a tree this build
  # cannot name. Every example above builds a commit the tree really holds, so the line that turns git's failure into a
  # sentence was reached by nothing and could be deleted with the file green.
  it 'refuses a commit the tree does not hold, naming the tree and what git said' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)

      output, status = build(root, dir.join('out'), '--sha', 'a' * 40)

      expect(status.exitstatus).to eq(2)
      expect(output).to include(root.to_s).and include('git failed in')
    end
  end

  # A host where the read command cannot be started is the other side of that refusal, and the suite skips on such a
  # host, so no example here reached the rescue either. A spawn that cannot find its command raises `SystemCallError`,
  # so this example raises what a host without git raises rather than emptying `PATH`: an empty `PATH` is not that
  # fault, because an interpreter whose launcher runs through a shell resolves the command against the tree and the
  # tree has a file of that name, which is what the JRuby jobs said. The sha puts the read on the path this sentence
  # covers, since reading the tree's own commit answers a raise of its own before it.
  it 'refuses a host where git is not a command, naming the command it reads the tree with' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)
      allow(Open3).to receive(:capture2e).and_wrap_original do |original, *arguments, **options|
        raise Errno::ENOENT, 'git' if arguments.first == 'git'

        original.call(*arguments, **options)
      end

      builder = build_class.new(:root => root)

      expect { builder.build(:into => dir.join('out'), :sha => 'a' * 40) }
        .to raise_error(BuiltGem::Unreadable, /git is not a command this host runs/)
    end
  end

  # A release states no sha: the commit it builds is the one the tree is at, so that read is the first a host without
  # git meets, and it answered a backtrace from the spawner rather than the sentence the rest of the file answers,
  # because the read called the spawner directly. Entered in process for the reason above, and it answers the class the
  # command line turns into its second exit.
  it 'refuses a host where git is not a command, on the commit read a release takes' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)
      allow(Open3).to receive(:capture2e).and_wrap_original do |original, *arguments, **options|
        raise Errno::ENOENT, 'git' if arguments.first == 'git'

        original.call(*arguments, **options)
      end

      builder = build_class.new(:root => root)

      expect { builder.build(:into => dir.join('out')) }
        .to raise_error(BuiltGem::Unreadable, /git is not a command this host runs/)
    end
  end

  # A build that answers success and leaves no file is the fault the file lookup exists for, and no tree produces it
  # through RubyGems: its runner writes the gem it built or it fails. So this example calls the build itself, with the
  # runner answering as one that succeeded and wrote nothing, which is the shape a host whose gem runner moved between
  # versions would have. The other side of the build is left as it is, so the tree is still read from its commit.
  it 'refuses a build that wrote no gem, rather than naming a file that is not there' do
    Dir.mktmpdir('build-gem') do |dir|
      dir = Pathname.new(dir)
      root = repository(dir)
      allow(Open3).to receive(:capture2e).and_wrap_original do |original, *arguments, **options|
        next ['', instance_double(Process::Status, :success? => true)] if arguments.include?('-rrubygems/gem_runner')

        original.call(*arguments, **options)
      end

      builder = build_class.new(:root => root)

      expect { builder.build(:into => dir.join('out')) }
        .to raise_error(BuiltGem::Unreadable, /wrote no gem/)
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
