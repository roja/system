# frozen_string_literal: true

# Checks every version a README names against the versions a caller can install: the ones RubyGems publishes under this
# gem's name, and the one this tree builds.
#
# The gemspec ships `lib/`, `LICENSE` and `README.md`, so the README a reader installs with the gem is the copy they
# read, and a version named there that nobody can install sends them to `gem install -v`, which answers that there is no
# such version. One did: the 2.0.0 README told a caller on 0.1.3 that 1.0.0 kept their calls working, and no 1.0.0 was
# ever published. The same fault in the CHANGELOG's newest entry was read by hand, twice, before a check read it.
#
#   ruby script/readme_versions.rb                          # this tree's README, RubyGems asked
#   ruby script/readme_versions.rb --root DIR               # the tree in DIR
#   ruby script/readme_versions.rb --readme FILE            # one file, which is how an example shows it a fault
#   ruby script/readme_versions.rb --published 0.1.3,0.1.1  # answer the query here instead of asking RubyGems
#   ruby script/readme_versions.rb --published-answer FILE  # read what RubyGems answers from a file
#   ruby script/readme_versions.rb --gem NAME               # the name the query is made under
#
# Silent and 0 when every version the README names can be installed, so a green answer is the absence of a line rather
# than the presence of a word. One line per version it cannot install, naming the line it appears on and both readings
# that failed. Two when a side cannot be read at all: no README, no version file, or a published answer that is not the
# list the query asked for, because a check that read nothing has verified nothing.

require 'json'
require 'open3'
require 'optparse'
require 'pathname'

# The versions a README names, against the ones a caller can install.
class ReadmeVersions
  # A version a gem is released under: three dotted numbers. Two are not, because a README states the Ruby versions it
  # supports beside its own, and reading `3.1` as a release would refuse a sentence that is right.
  VERSION = /\b\d+\.\d+\.\d+\b/

  # The version this tree builds, which is the one a reader installs from this tree and so the one a README states
  # before it is published.
  CURRENT = /VERSION\s*=\s*'([^']+)'/

  def initialize(root:, readme: nil, published: nil, answer: nil, gem_name: 'system')
    @root = Pathname.new(root).expand_path
    @readme = readme && Pathname.new(readme).expand_path
    @published = published
    @answer = answer
    @gem_name = gem_name
  end

  # 0 when every version the README names can be installed, 1 when one cannot, 2 when a side cannot be read.
  def run
    faults = named.count do |found|
      problem = fault(found)
      warn "refused: #{problem}" if problem
      problem
    end
    faults.zero? ? 0 : 1
  rescue SystemCallError, RuntimeError => e
    warn "refused: #{e.message}"
    2
  end

  private

  # Each version the file names, with the line it appears on, once per line even where a line names it twice. The file
  # is read as UTF-8 whatever the caller's locale says, as every other check here reads one: the README is UTF-8, and a
  # bare C locale reads it as US-ASCII, where the copyright sign in its last line is an invalid byte sequence and stops
  # the scan before it has read a version.
  def named
    text = path.read(:encoding => Encoding::UTF_8)
    text.each_line.with_index(1).flat_map do |line, number|
      line.scan(VERSION).uniq.map { |version| [version, number] }
    end
  end

  # What is wrong with one version the README names, and nil where a caller can install it.
  def fault((version, number))
    return if installed.include?(version)

    "#{path.basename}:#{number} names #{version}, which is neither published nor the version this tree builds " \
      "(#{current})"
  end

  # The versions a caller can install: what RubyGems serves, and what this tree would serve once it is published.
  def installed
    @installed ||= published + [current]
  end

  # The file this check reads: the one a caller named, or the README of the tree.
  def path
    @path ||= begin
      file = @readme || @root.join('README.md')
      raise "#{file} is not a file this check can read" unless file.file?

      file
    end
  end

  # The version this tree builds, which a README may state before it is published.
  def current
    @current ||= begin
      version = @root.join('lib', 'system', 'version.rb')
      raise "#{version} is not a file this check can read, so the version this tree builds cannot be named" unless
        version.file?

      # The version file is the tree's own UTF-8 text, and a bare C locale would read a comment or a string outside
      # ASCII as an invalid byte sequence before the version is found.
      found = version.read(:encoding => Encoding::UTF_8)[CURRENT, 1]
      raise "#{version} states no VERSION, so the version this tree builds cannot be named" if found.nil?

      found
    end
  end

  # The versions RubyGems publishes under this gem's name, read from the answer a caller gave or from the query.
  def published
    @published ||= listed(@answer || query)
  end

  # What RubyGems answers under this gem's name.
  def query
    output, status = Open3.capture2e('curl', '--silent', '--show-error', '--max-time', '20',
                                     '-H', 'Accept: application/json',
                                     "https://rubygems.org/api/v1/versions/#{@gem_name}.json")
    raise "the query for #{@gem_name} failed: #{output.lines.first}" unless status.success?

    # RubyGems answers UTF-8, and under a bare C locale the captured string is tagged US-ASCII, which makes a gem name
    # or an entry with letters outside ASCII an invalid byte sequence rather than text.
    output.dup.force_encoding(Encoding::UTF_8)
  end

  # The versions an answer names. An answer that is not the list the query asked for refuses rather than passing, since
  # a name RubyGems has never carried answers 404 with a sentence rather than a list.
  def listed(answer)
    entries = begin
      JSON.parse(answer)
    rescue JSON::ParserError
      nil
    end
    raise "the published answer is not a list of versions: #{answer.lines.first}" unless entries.is_a?(Array)

    entries.map do |entry|
      number = entry['number'] if entry.is_a?(Hash)
      raise "an entry of the published answer names no version: #{entry.inspect}" if number.nil?

      number
    end
  end
end

options = { :root => Pathname.new(__dir__).join('..') }

begin
  OptionParser.new do |parser|
    parser.banner = 'usage: ruby script/readme_versions.rb [--root DIR] [--readme FILE] [--published VERSIONS] ' \
                    '[--published-answer FILE] [--gem NAME]'
    parser.on('--root DIR', 'the tree to read, which defaults to the one this script is in') do |directory|
      options[:root] = Pathname.new(directory)
    end
    parser.on('--readme FILE', 'a file to read instead of the tree\'s README') do |file|
      options[:readme] = Pathname.new(file)
    end
    parser.on('--published VERSIONS', 'the versions RubyGems publishes, comma separated, for the query') do |list|
      options[:published] = list.split(',').map(&:strip)
    end
    parser.on('--published-answer FILE', 'a file holding what RubyGems answers, in place of the query') do |file|
      # RubyGems answers UTF-8, and a recorded answer is that text; read with the process encoding, an author's name
      # outside ASCII is an invalid byte sequence under a bare C locale rather than a name.
      options[:answer] = Pathname.new(file).read(:encoding => Encoding::UTF_8)
    end
    parser.on('--gem NAME', 'the name the query is made under') { |name| options[:gem_name] = name }
  end.parse!
rescue OptionParser::ParseError => e
  warn "readme_versions: #{e.message} (--root DIR, --readme FILE, --published VERSIONS, --published-answer FILE, " \
       '--gem NAME)'
  exit 2
end

# The parser leaves what it does not know in `ARGV`, so an argument nobody states would be dropped and the check would
# answer its default question with nothing to say.
unless ARGV.empty?
  warn "readme_versions: #{ARGV.first} is not an option (--root DIR, --readme FILE, --published VERSIONS, " \
       '--published-answer FILE, --gem NAME)'
  exit 2
end

exit ReadmeVersions.new(**options).run
