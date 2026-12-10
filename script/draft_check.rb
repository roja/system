# frozen_string_literal: true

# Answers whether the draft release this repository carries is the gem its own tree builds.
#
#   ruby script/draft_check.rb                              # the newest draft, held against this tree's commit
#   ruby script/draft_check.rb --tag v1.0.0 --sha SHA       # one draft, and another commit
#   ruby script/draft_check.rb --release FILE --root DIR    # a release the caller already has, which is how a fault is
#                                                          # shown to this check
#
# A release is two documents about one file: the body, which states the digest, the byte count and the version, and the
# asset beside it. Both are held against the gem the named commit builds, because a draft can be internally consistent
# and still be the previous tree's: on 9 Dec a commit that touched the README moved the digest of the gem a draft would
# publish while leaving its byte count at 28,672, and only a person measuring afterwards found it.
#
# Silent and 0 when the two agree, so a green answer is the absence of a line rather than the presence of a word. One
# line per disagreement and 1 when they do not, naming both values. Two when one of the sides cannot be read at all: a
# draft nobody could read is not a draft that agreed.

require 'digest'
require 'json'
require 'open3'
require 'optparse'
require 'pathname'
require 'rbconfig'
require 'rubygems/package'
require 'tmpdir'

# The draft release, held against the gem the commit it names builds.
class DraftCheck
  # The epoch a build here stamps. It is RubyGems' own default, 1980-01-02, which is the day after the earliest a zip
  # can carry, and it is passed rather than inherited so an older RubyGems, whose default is the day of the build,
  # stamps the same bytes.
  EPOCH = 315_619_200

  # The three figures a release body states about the file it carries.
  STATED = {
    'digest' => /sha256 `(?<value>\h{64})`/,
    'size' => /(?<value>\d+) bytes/,
    'version' => /-v (?<value>[\w.]+)/
  }.freeze

  # Raised when one of the two sides cannot be read at all.
  class Unreadable < StandardError; end

  # @param release [Hash] the release as the API answers it: its tag, its target, its body and its assets.
  # @param root [Pathname] the tree the commit is read from.
  # @param sha [String, nil] the commit to build, by default the one this tree is at.
  def initialize(release:, root:, sha: nil)
    @release = release
    @root = Pathname.new(root)
    @sha = sha
  end

  # Every disagreement between the draft and the tree, each naming both values, and empty when they agree.
  #
  # @return [Array<String>]
  # @raise [Unreadable] when one of the sides cannot be read.
  def faults
    raise Unreadable, 'the draft carries no asset, so there is no file to hold against the tree' if asset.nil?
    raise Unreadable, "#{sha.inspect} is not a commit this tree can name" unless sha.match?(/\A\h{40}\z/)

    stated_faults + [tagged, carried].compact
  end

  private

  # The three figures the body states, each against the tree.
  def stated_faults
    [stated('digest', built['digest']), stated('size', built['size'].to_s), stated('version', built['version'])].compact
  end

  # One line where the body's figure and the tree's differ, naming both, and nil where they agree.
  def stated(name, value)
    body = @release['body'].to_s
    written = body[STATED.fetch(name), :value]
    return "the body states no #{name}; the tree builds #{value}" if written.nil?
    return if written == value

    "the body states #{name} #{written} but the tree builds #{value}"
  end

  # The tag the draft will publish under, which is the version with a `v` in front of it here.
  def tagged
    tag = @release['tag_name'].to_s
    return if tag == "v#{built['version']}"

    "the draft is tagged #{tag} but the tree builds #{built['version']}"
  end

  # The file GitHub already holds for this draft, which can be the one before the body was corrected.
  def carried
    return if asset['digest'] == "sha256:#{built['digest']}"

    "the asset GitHub carries is #{asset['digest'].inspect} but the tree builds sha256:#{built['digest']}"
  end

  def asset
    Array(@release['assets']).first
  end

  # The commit to build. The tree this check runs in, not the one the draft names: a draft can name the commit it was
  # cut at and still be behind a shipped file that moved since, which is what happened on 9 Dec and would pass here if
  # the draft were allowed to choose the tree it was held against.
  def sha
    @sha ||= run('git', 'rev-parse', 'HEAD', :chdir => @root.to_s).strip
  end

  # The figures of the gem the named commit builds.
  def built
    @built ||= Dir.mktmpdir('system-draft') do |temporary|
      figures(build(extract(temporary)))
    end
  end

  # The tree the named commit holds, unpacked where this check can build it. An archive of the commit rather than a
  # checkout, so a working copy on another platform, or one with a file half written, cannot answer for the tree.
  #
  # Each file's mode is then set from the commit rather than from what the extraction left behind: a gem stores the mode
  # of every file it carries, so an extraction that let the ambient umask through would build different bytes on a host
  # that sets it differently. Git records two modes, which is all a gem can hold.
  def extract(temporary)
    tree = Pathname.new(temporary).join('tree')
    tree.mkpath
    archive = Pathname.new(temporary).join('tree.tar')
    run('git', 'archive', '--output', archive.to_s, sha, :chdir => @root.to_s)

    # Both names are relative to the directory tar runs in. An absolute path is not, on Windows: a drive letter reads
    # as the `host:` a remote archive is named with, and tar answers "Cannot connect to D:" rather than unpacking.
    run('tar', '-xf', archive.basename.to_s, '-C', tree.basename.to_s, :chdir => temporary)
    modes(tree)
    tree
  end

  # The mode each file in the commit is recorded with, written onto the copy this check builds.
  def modes(tree)
    run('git', 'ls-tree', '-r', sha, :chdir => @root.to_s).each_line do |line|
      mode, _type, _object, path = line.split(/\s+/, 4)
      File.chmod(mode == '100755' ? 0o755 : 0o644, tree.join(path.strip))
    end
  end

  # The gem the tree builds, at the epoch every release here stamps.
  def build(tree)
    spec = tree.glob('*.gemspec').first
    raise Unreadable, "#{sha} holds no gemspec, so there is no gem the tree can build" if spec.nil?

    run(RbConfig.ruby, '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)', '--', 'build',
        spec.basename.to_s, :env => { 'SOURCE_DATE_EPOCH' => EPOCH.to_s }, :chdir => tree.to_s)

    gem_file = tree.glob('*.gem').first
    raise Unreadable, "#{sha} built no gem, so there is nothing to hold the draft against" if gem_file.nil?

    gem_file
  end

  def figures(gem_file)
    { 'digest' => Digest::SHA256.file(gem_file).hexdigest, 'size' => gem_file.size,
      'version' => Gem::Package.new(gem_file.to_s).spec.version.to_s }
  end

  # A command that has to succeed: anything else means this check could not read one of its two sides.
  def run(*command, chdir:, env: {})
    output, status = Open3.capture2e(env, *command, :chdir => chdir)
    raise Unreadable, "#{command.first} failed in #{@root}:\n#{output}" unless status.success?

    output
  end

  # The draft a repository carries, read from the API so the figures held are the ones a reader would see.
  class Drafts
    def initialize(repo:, tag: nil, releases: nil)
      @repo = repo
      @tag = tag
      @releases = releases
    end

    # The release the tag names, or the newest draft when no tag is given.
    def latest
      drafts = releases.select { |release| release['draft'] && (@tag.nil? || release['tag_name'] == @tag) }
      draft = drafts.max_by { |release| release['created_at'].to_s }
      raise Unreadable, "no draft release#{" tagged #{@tag}" if @tag} in #{@repo}" if draft.nil?

      draft
    end

    private

    # Every release the repository carries, refused unless it is the room a choice can be made from: a pair read as a
    # release answers nil for its tag, so the comparison dies there rather than this check refusing.
    def releases
      carried = @releases || asked
      return carried if carried.is_a?(Array) && carried.all?(Hash)

      raise Unreadable, 'the answer is not a list of releases, so there is no draft to hold against the tree: ' \
                        "#{carried.inspect}"
    end

    # What the API answers for the releases this repository carries.
    def asked
      output, status = Open3.capture2e('gh', 'api', "repos/#{@repo}/releases?per_page=100")
      raise Unreadable, "gh api failed:\n#{output}" unless status.success?

      JSON.parse(output)
    rescue JSON::ParserError => e
      raise Unreadable, "the answer is not a list of releases (#{e.message}):\n#{output}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  repo = 'roja/system'
  tag = nil
  sha = nil
  file = nil
  releases = nil
  root = Pathname.new(__dir__).join('..').expand_path

  begin
    OptionParser.new do |parser|
      parser.banner = 'usage: ruby script/draft_check.rb [--repo OWNER/REPO] [--tag TAG] [--sha SHA] ' \
                      '[--release FILE] [--releases FILE] [--root DIR]'
      parser.on('--repo OWNER/REPO', 'the repository whose draft is read') { |value| repo = value }
      parser.on('--tag TAG', 'the draft to read, by default the newest') { |value| tag = value }
      parser.on('--sha SHA', 'the commit to build, by default the one this tree is at') { |value| sha = value }
      parser.on('--release FILE', 'a release the caller already has, instead of asking GitHub') { |value| file = value }
      parser.on('--releases FILE', 'the releases the repository carries, instead of asking GitHub') do |value|
        releases = value
      end
      parser.on('--root DIR', 'the tree to read the commit from') { |value| root = Pathname.new(value) }
    end.parse!
  rescue OptionParser::ParseError => e
    warn "draft_check: #{e.message} (--repo, --tag, --sha, --release, --releases, --root)"
    exit 2
  end

  # `parse!` takes out the options it knows and leaves everything else in `ARGV`, so an argument nobody states would
  # otherwise be dropped and this check would answer about the newest draft, silently and with 0, which is the answer it
  # gives when a draft agrees. A caller who mistyped an option would read that as a pass.
  unless ARGV.empty?
    warn "draft_check: #{ARGV.first} is not an option (--repo, --tag, --sha, --release, --releases, --root)"
    exit 2
  end

  draft = begin
    if releases
      DraftCheck::Drafts.new(:repo => repo, :tag => tag,
                             :releases => JSON.parse(Pathname.new(releases).read)).latest
    elsif file
      JSON.parse(Pathname.new(file).read)
    else
      DraftCheck::Drafts.new(:repo => repo, :tag => tag).latest
    end
  rescue DraftCheck::Unreadable => e
    warn "draft_check: #{e.message}"
    exit 2
  rescue SystemCallError, JSON::ParserError => e
    warn "draft_check: #{file || releases} could not be read: #{e.message}"
    exit 2
  end

  faults = begin
    DraftCheck.new(:release => draft, :root => root, :sha => sha).faults
  rescue DraftCheck::Unreadable => e
    warn "draft_check: #{e.message}"
    exit 2
  end

  faults.each { |fault| warn "draft_check: #{fault}" }
  exit(faults.empty? ? 0 : 1)
end
