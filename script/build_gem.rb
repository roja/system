# frozen_string_literal: true

# Builds the gem a release states, from a commit rather than from the copy of it a working directory holds. This is the
# one build the project has: the draft comparison, the release notes and `rake build` all speak through it.
#
#   ruby script/build_gem.rb                         # this tree, written into pkg/
#   ruby script/build_gem.rb --output somewhere      # written into somewhere
#   ruby script/build_gem.rb --root DIR --sha SHA    # one commit of another tree
#
# A gem carries the mode of every file it holds, and RubyGems takes that mode from the file it finds on disk while git
# records one bit of it, whether the file is executable. So a build from a working directory stamps whatever its umask
# and its editing tools left behind, and one commit built in a worktree and in a clone whose files only their owner can
# read answered two digests for the same content. A digest is what a release asserts, and a release nobody else can
# rebuild byte for byte is one nobody can check, so the tree is read from the commit and each file's mode is written
# from the commit with it. The epoch is passed for the same reason: it is the default, and a build on an older RubyGems
# would otherwise stamp the day it ran.

require 'digest'
require 'fileutils'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'rubygems/package'
require 'tmpdir'

# The gem one commit builds, in one directory, whatever copy of that commit is beside it.
class BuiltGem
  # The epoch a build here stamps: RubyGems' own default, 1980-01-02, the day after the earliest a zip can carry.
  EPOCH = 315_619_200

  # Raised when one of the sides this build reads cannot be read at all.
  class Unreadable < StandardError; end

  # @param root [Pathname, String] a directory in the repository whose commit is built.
  def initialize(root:)
    @root = Pathname.new(root).expand_path
  end

  # The gem the commit builds, written into +into+ and answered by its path there.
  #
  # @param into [Pathname, String] the directory the file is written into, which is made if it is not there.
  # @param sha [String, nil] the commit, by default the one this tree is at.
  # @return [Pathname]
  # @raise [Unreadable] when the commit, the tree or the build cannot be read.
  def build(into:, sha: nil)
    into = Pathname.new(into).expand_path
    commit = sha || committed
    FileUtils.mkdir_p(into)
    Dir.mktmpdir('system-build') do |temporary|
      build_in(extract(Pathname.new(temporary), commit), into)
    end
  end

  # The figures a release states about the file a build wrote, and the packaging tool that stamped it: a gem carries
  # the version of the RubyGems that built it in its metadata, so this is the one figure that says which tool answered
  # the digest beside it.
  #
  # @param gem_file [Pathname, String] the file, as this build left it.
  # @return [Hash] its digest, its byte count, the version it publishes and the RubyGems that built it.
  def self.figures(gem_file)
    spec = Gem::Package.new(gem_file.to_s).spec
    { 'digest' => Digest::SHA256.file(gem_file).hexdigest, 'size' => File.size(gem_file.to_s),
      'version' => spec.version.to_s, 'rubygems' => spec.rubygems_version.to_s }
  end

  private

  # The commit this tree is at, which is the one a release builds.
  def committed
    @committed ||= begin
      output, status = capture('git', 'rev-parse', 'HEAD')
      unless status.success?
        raise Unreadable, "#{@root} holds no commit: a mode taken from the copy here would move the digest, and " \
                          "there is no tree to take one from (#{output.strip.lines.first.to_s.strip})"
      end

      output.strip
    end
  end

  # The tree the commit holds, unpacked where this build can read it. An archive of the commit rather than the working
  # copy, so a checkout on another platform, or one with a file half written, cannot answer for the tree.
  #
  # The archive is read entry by entry rather than by unpacking a tar with a command, so a host needs nothing but git,
  # and the line endings the commit records are the ones written: a host that converts them converts the archive too.
  def extract(temporary, commit)
    tree = temporary.join('tree')
    tree.mkpath
    archive = temporary.join('tree.tar')
    run('git', '-c', 'core.autocrlf=false', 'archive', '--format=tar', "--output=#{archive}", commit)
    File.open(archive, 'rb') do |file|
      Gem::Package::TarReader.new(file) do |tar|
        tar.each do |entry|
          next unless entry.file?

          path = tree.join(*entry.full_name.split('/'))
          FileUtils.mkdir_p(path.dirname)
          path.binwrite(entry.read)
        end
      end
    end
    modes(tree, commit)
    tree
  end

  # The mode each file in the commit is recorded with, written onto the copy this build makes. Git records two of them,
  # which is all a gem can hold.
  def modes(tree, commit)
    run('git', 'ls-tree', '-r', commit).each_line do |line|
      mode, _type, _object, path = line.split(/\s+/, 4)
      File.chmod(mode == '100755' ? 0o755 : 0o644, tree.join(path.strip))
    end
  end

  # The gem the unpacked tree builds, moved out of it and answered.
  def build_in(tree, into)
    run_build(tree)
    file = written(tree)
    FileUtils.mv(file.to_s, into.join(file.basename).to_s)
    into.join(file.basename)
  end

  # RubyGems' build, in the unpacked tree. The command is RubyGems' own runner rather than the `gem` a PATH holds,
  # because on Windows that is a batch file a JRuby child cannot start.
  def run_build(tree)
    spec = gemspec(tree)
    output, status = Open3.capture2e({ 'SOURCE_DATE_EPOCH' => EPOCH.to_s }, RbConfig.ruby,
                                     '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)', '--', 'build',
                                     spec.basename.to_s, :chdir => tree.to_s)
    raise Unreadable, "the gem did not build from #{@root}:\n#{output}" unless status.success?

    output
  end

  # The one file the build wrote in the unpacked tree.
  def written(tree)
    file = tree.glob('*.gem')
    raise Unreadable, "the build from #{@root} wrote no gem, so there is nothing to name" if file.empty?

    file.first
  end

  # The one gemspec the tree to build is named by.
  def gemspec(tree)
    found = tree.glob('*.gemspec')
    raise Unreadable, "#{@root} holds no gemspec, so there is no gem the tree can build" if found.empty?
    raise Unreadable, "#{@root} holds #{found.length} gemspecs, so the tree to build cannot be named" unless found.one?

    found.first
  end

  # The output of a command and its status, run where the tree is. A host that does not run the command is one fault
  # whichever read meets it, so both the commit read and the tree read answer the same sentence for it.
  def capture(*command)
    Open3.capture2e(*command, :chdir => @root.to_s)
  rescue SystemCallError
    raise Unreadable, "#{command.first} is not a command this host runs, and this build reads the tree with it"
  end

  # A command that has to succeed, run where the tree is: anything else means this build could not read one of the two
  # sides it holds together.
  def run(*command)
    output, status = capture(*command)
    raise Unreadable, "#{command.first} failed in #{@root}:\n#{output}" unless status.success?

    output
  end
end

if $PROGRAM_NAME == __FILE__
  root = Pathname.new(__dir__).join('..').expand_path
  sha = nil
  into = nil

  arguments = ARGV.dup
  until arguments.empty?
    case (argument = arguments.shift)
    when '--root' then root = Pathname.new(arguments.shift.to_s)
    when '--sha' then sha = arguments.shift
    when '--output' then into = Pathname.new(arguments.shift.to_s)
    when '--help', '-h'
      puts 'usage: ruby script/build_gem.rb [--root DIR] [--sha SHA] [--output DIR]'
      exit 0
    else
      warn "build_gem: #{argument} is not an option (--root, --sha, --output)"
      exit 2
    end
  end

  file = begin
    BuiltGem.new(:root => root).build(:into => into || root.join('pkg'), :sha => sha)
  rescue BuiltGem::Unreadable => e
    warn "build_gem: #{e.message}"
    exit 2
  end

  figures = BuiltGem.figures(file)
  puts "built: #{file} #{figures['size']} bytes sha256 #{figures['digest']} RubyGems #{figures['rubygems']}"
  exit 0
end
