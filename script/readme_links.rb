# frozen_string_literal: true

# Checks every file the README points at against the files the gem carries.
#
# The gemspec ships `lib/`, `LICENSE` and `README.md`, so the README a reader installs with the gem is the copy they
# read: `gem contents` puts it beside the library, and a documentation site renders it next to the API. A reference in
# that copy to a file the gem does not carry is a dead end where the reader is standing, and the two that matter are the
# ones the README offers as its own backing: the measurements behind the headline claims, and the changelog of every
# answer that changed. Four references in the 1.0.0 candidate point outside the file RubyGems serves, and they were
# found by reading a build rather than the checkout, which is what this check does.
#
#   ruby script/readme_links.rb             # the gem this tree builds
#   ruby script/readme_links.rb --root DIR  # the tree in DIR
#   ruby script/readme_links.rb --gem FILE  # a gem the caller already has, which is how a fault is shown to this check
#
# Silent and 0 when every reference resolves, so a green answer is the absence of a line rather than the presence of a
# word. One line per reference the gem leaves out, naming both the reference and where it points. Two when a side cannot
# be read at all: a tree whose gemspec cannot be named or whose gem will not build, and a gem carrying no README,
# because a check that read nothing has verified nothing.

require 'fileutils'
require 'open3'
require 'optparse'
require 'pathname'
require 'rbconfig'
require 'rubygems/package'
require 'tmpdir'

# The references a README makes, against the files the gem it ships in carries.
class ReadmeLinks
  # The two shapes a reference takes: an HTML attribute, and a markdown link. A `srcset` holds one attribute's worth of
  # a list and a markdown target may be followed by its title, so both are cut to the file they name before they are
  # held against the gem.
  ATTRIBUTE = /\b(?:href|src|srcset)="(?<value>[^"]*)"/
  MARKDOWN = /\]\((?<value>[^)]*)\)/

  # A reference that points at no file in the gem: another scheme, or another host. An anchor in this document is
  # neither, and it is left out by the fragment cut rather than here, so there is one place that decides it.
  ELSEWHERE = %r{\A(?:[a-z][a-z0-9+.-]*:|//)}

  # @param root [String] the tree whose gem is read, which is this script's own unless a caller names another.
  # @param gem [String, nil] a gem to read instead of building one, which is how an example hands this check a fault.
  def initialize(root:, gem: nil)
    @root = Pathname.new(root).expand_path
    @gem = gem && Pathname.new(gem).expand_path
  end

  # 0 when every reference in the shipped README resolves, 1 when one does not, 2 when this check cannot read a side.
  def run
    faults = 0
    Dir.mktmpdir('system-readme-links') do |temporary|
      into = Pathname.new(temporary)
      unpack(artefact(into.join('build')), into.join('gem'))
      faults = check(into.join('gem'))
    end
    faults.zero? ? 0 : 1
  rescue SystemCallError, RuntimeError => e
    warn "refused: #{e.message}"
    2
  end

  private

  # The gem to read: the one the caller handed this check, or the one this tree builds.
  def artefact(into)
    return @gem if @gem

    build(into)
  end

  # The gem this tree's gemspec builds, written outside the tree so no artefact lands in it. The tree as it stands is
  # what is read, unlike the checks that measure bytes: what a gemspec decides is which files a gem carries, and a
  # working copy with other line endings carries the same ones. The command is RubyGems' own runner rather than the
  # `gem` a PATH holds, because on Windows that is a batch file a JRuby child cannot start.
  def build(into)
    gemspec = @root.glob('*.gemspec')
    raise "#{@root} holds #{gemspec.length} gemspecs, so the tree to build cannot be named" unless gemspec.length == 1

    FileUtils.mkdir_p(into)
    artefact = into.join('system-check.gem')
    output, status = Open3.capture2e(RbConfig.ruby, '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)',
                                     '--', 'build', gemspec.first.basename.to_s, '--output', artefact.to_s,
                                     :chdir => @root.to_s)
    raise "the gem did not build in #{@root}:\n#{output}" unless status.success?

    artefact
  end

  # The gem's own files, where the README in it can be read beside them.
  def unpack(artefact, into)
    raise "#{artefact} is not a file this check can read" unless artefact.file?

    FileUtils.mkdir_p(into)
    Gem::Package.new(artefact.to_s).extract_files(into.to_s)
  rescue Gem::Package::Error => e
    raise "the gem at #{artefact} could not be read: #{e.message}"
  end

  # Each reference held against the gem it ships in, and the number the gem left out.
  def check(into)
    readme = into.join('README.md')
    raise 'the gem carries no README, so this check has no reference to read' unless readme.file?

    references(readme).count do |reference|
      problem = fault(into, reference)
      refuse(problem) if problem
      problem
    end
  end

  # Whether a reference climbs out of the gem, which no gem can carry: a path is read against the root the README sits
  # at, and one that leaves it names a file the reader will never find beside it.
  def outside?(reference)
    Pathname.new(reference).cleanpath.to_s.start_with?('..')
  end

  # What is wrong with one reference, and nil where the gem carries it.
  def fault(into, reference)
    return "README.md points at `#{reference}`, which is outside the gem" if outside?(reference)
    return if into.join(reference).exist?

    "README.md points at `#{reference}`, which the gem does not carry"
  end

  # The paths the README names, once each. A reference that points at another scheme or another host is not this gem's
  # to carry, and the same file named twice is reported once.
  def references(readme)
    body = readme.read(:encoding => Encoding::UTF_8)
    stated = body.scan(ATTRIBUTE).flatten.flat_map { |value| value.split(',') }
    (stated + body.scan(MARKDOWN).flatten).filter_map { |value| target(value) }.uniq
  end

  # The file a reference names: the URL out of a `srcset` entry or a markdown target with a title, and the path out of
  # a URL that carries a fragment or a query.
  def target(value)
    path = value.strip.split(/\s+/).first.to_s
    return if path.empty? || path.match?(ELSEWHERE)

    path = path.split('?').first.to_s.split('#').first.to_s
    decode(path) unless path.empty?
  end

  # A path stated with a percent-encoded character names the file that character stands for, so it is decoded before it
  # is looked for: a check that looked for `caf%C3%A9` would refuse a file the gem carries.
  def decode(path)
    path.gsub(/%\h{2}/) { |escape| escape[1..].hex.chr }.force_encoding(Encoding::UTF_8)
  end

  def refuse(problem)
    warn "refused: #{problem}"
  end
end

options = { :root => Pathname.new(__dir__).join('..') }

begin
  OptionParser.new do |parser|
    parser.banner = 'usage: ruby script/readme_links.rb [--root DIR] [--gem FILE]'
    parser.on('--root DIR', 'the tree to build and read, which defaults to the one this script is in') do |directory|
      options[:root] = Pathname.new(directory)
    end
    parser.on('--gem FILE', 'a built gem to read instead of building one') do |file|
      options[:gem] = Pathname.new(file)
    end
  end.parse!
rescue OptionParser::ParseError => e
  warn "readme_links: #{e.message} (--root DIR, --gem FILE)"
  exit 2
end

# The parser leaves what it does not know in `ARGV`, so an argument nobody states would be dropped and the check would
# answer its default question with nothing to say.
unless ARGV.empty?
  warn "readme_links: #{ARGV.first} is not an option (--root DIR, --gem FILE)"
  exit 2
end

exit ReadmeLinks.new(**options).run
