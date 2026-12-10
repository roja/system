# frozen_string_literal: true

# Checks the two figures the README states about the size of this gem against the gem a release builds: the bytes it
# takes unpacked, and the bytes of the file RubyGems serves. Every other claim the README makes about itself is read off
# something the tree holds, and these two were read by hand until they were wrong twice, so they are read here.
#
# The tree is the committed one, not the checkout, because the file RubyGems serves is built from the repository: a
# working copy on a platform that rewrites line endings holds other bytes, and this gem's whole size is those bytes. A
# root that is not a repository is read as it stands, which is how an example hands this check a fault.
#
#   ruby script/size_check.rb             # this tree
#   ruby script/size_check.rb --root DIR  # the tree in DIR
#
# A README that states no figure is refused rather than passed: a check that read nothing has verified nothing. So is a
# tree this check cannot use, named rather than described as an errno: one holding no README, no gemspec or two, a gem
# that will not build, or a repository with nothing committed to archive.

require 'fileutils'
require 'open3'
require 'optparse'
require 'pathname'
require 'rbconfig'
require 'rubygems/package'
require 'tmpdir'

# The size the README states, against the size of the gem this tree builds.
class SizeCheck
  # The places the README states what the gem takes installed. The rendered claims block is now the only one: the
  # prose sentence beside it went with the rewrite that gave each claim a single line, and its pattern stays, so a
  # README that states the figure twice is still checked at both. The size of the file it is served as is stated by
  # the release body, which `script/release_notes.rb --check` reads against the artefact.
  INSTALLED = [/unpacks to ([\d,]+) KiB/, /([\d,]+) KiB installed/].freeze
  ARTEFACT = [/`\.gem` is ([\d,]+) KiB/].freeze

  # The tree to read, which is this script's own unless a caller names another.
  def initialize(root:)
    @root = Pathname.new(root).expand_path
    @refusals = 0
  end

  # Every check, each printed as it is made, and the number that refused.
  def run
    measured
    compare
    @refusals
  rescue SystemCallError, RuntimeError => e
    refuse(e.message)
    @refusals
  end

  private

  # The tree a release builds: the committed files, or the tree as it stands where there is no repository to ask. The
  # conversion is pinned off, because a host that converts line endings converts the archive too: measured here, the
  # same tree archives 7,515 carriage returns on a host with `core.autocrlf` true and none with it false.
  def release_tree(into)
    return @root unless repository?

    FileUtils.mkdir_p(into)
    archive = into.dirname.join('tree.tar')
    output, status = Open3.capture2e('git', '-c', 'core.autocrlf=false', 'archive', '--format=tar',
                                     "--output=#{archive}", 'HEAD', :chdir => @root.to_s)
    raise "the committed tree could not be read in #{@root}:\n#{output}" unless status.success?

    unpack(archive, into)
    into
  end

  # Whether this root is inside a repository, whose committed files are the ones a release carries.
  def repository?
    _output, status = Open3.capture2e('git', 'rev-parse', '--git-dir', :chdir => @root.to_s)

    status.success?
  rescue SystemCallError
    false
  end

  # A tar of the committed files, written out entry by entry so that no tool has to be on the host. The handle is
  # closed by its own block: a tar left open cannot be removed on Windows, and the temporary directory is removed.
  def unpack(archive, into)
    File.open(archive, 'rb') do |file|
      Gem::Package::TarReader.new(file) do |tar|
        tar.each do |entry|
          next unless entry.file?

          path = into.join(*entry.full_name.split('/'))
          FileUtils.mkdir_p(path.dirname)
          path.binwrite(entry.read)
        end
      end
    end
  end

  # The two figures: the bytes the gem takes unpacked, and the bytes of the file it is served as.
  def measured
    Dir.mktmpdir('system-size') do |temporary|
      temporary = Pathname.new(temporary)
      tree = release_tree(temporary.join('tree'))
      @readme = readme(tree)
      artefact = build(tree, temporary.join('build'))
      @unpacked = unpacked(artefact, temporary.join('unpacked'))
      @artefact = artefact.size
    end
  end

  # The README the figures are stated in, refused in this check's own words when the tree holds none: a tree pointed at
  # by mistake would otherwise answer the errno a reader has to decode, where every other refusal here names the tree
  # and says what could not be done with it.
  def readme(tree)
    path = tree.join('README.md')
    raise "#{tree} holds no README, so this check has no figure to hold" unless path.file?

    path.read(:encoding => Encoding::UTF_8)
  end

  # The gem this tree's gemspec builds, written outside it so no artefact lands in the tree. The command is RubyGems'
  # own runner rather than the `gem` a PATH holds, because on Windows that is a batch file a JRuby child cannot start.
  def build(tree, into)
    gemspec = tree.glob('*.gemspec')
    raise "#{tree} holds #{gemspec.length} gemspecs, so the tree to build cannot be named" unless gemspec.length == 1

    FileUtils.mkdir_p(into)
    artefact = into.join('system-check.gem')
    output, status = Open3.capture2e(RbConfig.ruby, '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)',
                                     '--', 'build', gemspec.first.basename.to_s, '--output', artefact.to_s,
                                     :chdir => tree.to_s)
    raise "the gem did not build in #{tree}:\n#{output}" unless status.success?

    artefact
  end

  # The bytes the gem takes installed: every file it unpacks, which is what a caller's gem directory holds.
  def unpacked(artefact, into)
    FileUtils.mkdir_p(into)
    Gem::Package.new(artefact.to_s).extract_files(into.to_s)
    into.glob('**/*').select(&:file?).sum(&:size)
  end

  # Each figure the README states, against the bytes that decide it, in whole KiB as a reader counts them.
  def compare
    stated = statements
    return refuse('the README states no size, so this check has nothing to verify') if stated.empty?

    stated.each do |name, numbers, phrase, bytes|
      figure = kib(bytes)
      wrong = numbers.reject { |number| number == figure }
      next puts("ok: #{phrase} #{figure} KiB, which is the figure the README states") if wrong.empty?

      refuse("#{name}: the README states #{wrong.uniq.join(', ')} KiB and #{phrase} #{figure} KiB")
    end
  end

  # The figures the README states, as the name a refusal carries, the numbers it states, the words it states them in,
  # and the bytes that decide them. A figure the README does not state is left out rather than passed.
  def statements
    [['the installed size', INSTALLED, 'it unpacks to', @unpacked],
     ['the .gem size', ARTEFACT, 'its .gem is', @artefact]].filter_map do |name, patterns, phrase, bytes|
      numbers = patterns.flat_map { |pattern| @readme.scan(pattern).flatten }.map { |number| number.delete(',').to_i }
      [name, numbers, phrase, bytes] unless numbers.empty?
    end
  end

  # The whole KiB a reader counts: the bytes over 1024, rounded to the nearest, which is the reading a card and a
  # measurement entry of the same 87,666 bytes disagreed on.
  def kib(bytes)
    (bytes / 1024.0).round
  end

  def refuse(problem)
    @refusals += 1
    warn "refused: #{problem}"
  end
end

options = { :root => Pathname.new(__dir__).join('..') }

# A mistyped option reached the top of this file as a Ruby backtrace and exit 1, where every other check in `script/`
# prints one sentence and exits 2: a reader of a job's log could not tell the check's own refusal from a fault in it.
begin
  OptionParser.new do |parser|
    parser.banner = 'usage: ruby script/size_check.rb [--root DIR]'
    parser.on('--root DIR', 'the tree to build and read, which defaults to the one this script is in') do |directory|
      options[:root] = Pathname.new(directory)
    end
  end.parse!
rescue OptionParser::ParseError => e
  warn "size_check: #{e.message} (--root DIR)"
  exit 2
end

# And the parser leaves what it does not know in `ARGV`, so an argument nobody states was dropped and the check answered
# its default question with `ok`: a mistyped option in a job reads as the figure having been checked.
unless ARGV.empty?
  warn "size_check: #{ARGV.first} is not an option (--root DIR)"
  exit 2
end

exit SizeCheck.new(**options).run.zero? ? 0 : 1
