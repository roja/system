# frozen_string_literal: true

# Refuses a release this tree cannot back: the version in `lib/system/version.rb`, the newest entry in the CHANGELOG,
# every `@since` and `@deprecated` tag the library carries, and the versions RubyGems already publishes under this name.
#
#   ruby script/release_check.rb                      # the check a release runs, RubyGems query included
#   ruby script/release_check.rb --offline            # the same without the query, for a machine with no network
#   ruby script/release_check.rb --published 0.1.3    # answer the query here instead of asking RubyGems
#   ruby script/release_check.rb --root DIR           # check another tree, which is how a fault can be shown to it
#
# `--published-answer FILE` reads what RubyGems answers from a file instead of asking, which is how the reading half of
# the query is shown a fault without a network.
#
# A query that cannot be answered refuses the release rather than passing it: a version that cannot be placed against
# the published ones is not one a caller can rely on. Pass `--offline` to say so deliberately.

require 'json'
require 'optparse'
require 'open3'
require 'pathname'

# The tree under check, and what the caller said about it.
class ReleaseCheck
  # The heading a CHANGELOG entry carries: `## [1.0.0] - 2026-12-06`.
  HEADING = /^## \[([^\]]+)\] - \d{4}-\d{2}-\d{2}$/

  # A tag naming the release a method arrived or went in.
  TAG = /@(?:since|deprecated) (\d[\w.]*)/

  def initialize(root:, offline: false, published: nil, answer: nil)
    @root = Pathname.new(root).expand_path
    @offline = offline
    @published = published
    @answer = answer
  end

  # Run every check, printing one line each, and return the number of them that refused.
  def run
    refusals = 0

    checks.each do |name, check|
      problem = check.call
      if problem == :skipped
        puts "skipped: #{name}"
      elsif problem
        refusals += 1
        warn "refused: #{name}: #{problem}"
      else
        puts "ok: #{name}"
      end
    end

    refusals
  end

  # The version this tree would publish, or nil where version.rb cannot be read.
  def version
    file = @root.join('lib', 'system', 'version.rb')
    return unless file.exist?

    text = file.read(:encoding => Encoding::UTF_8)
    text[/VERSION = '([^']+)'/, 1]
  end

  # Every version the CHANGELOG has an entry for, newest first, as written.
  def shipped
    file = @root.join('CHANGELOG.md')
    return [] unless file.exist?

    file.read(:encoding => Encoding::UTF_8).scan(HEADING).flatten
  end

  # Every tag in the library, as a pair of the version it names and where it sits.
  def tags
    Dir.glob(@root.join('lib', '**', '*.rb')).flat_map do |path|
      text = File.read(path, :encoding => Encoding::UTF_8)
      text.scan(TAG).flatten.map { |named| [named, Pathname.new(path).relative_path_from(@root).to_s] }
    end
  end

  # The versions RubyGems publishes under this gem's name, newest first, or the refusal that says this version cannot
  # be placed among them.
  def published_versions
    return @published if @published

    Published.versions(@answer, gem_name)
  end

  private

  def checks
    {
      'version.rb states a version' => proc { 'it states none' unless version },
      'the CHANGELOG exists' => proc { 'there is no CHANGELOG.md' unless @root.join('CHANGELOG.md').exist? },
      'the CHANGELOG names the version in version.rb' => method(:newest_entry),
      'every @since and @deprecated names a released version' => method(:unreleased_tags),
      'the version is above every published one' => method(:published)
    }
  end

  # A reader looks for the released version at the top of the file, so a heading that has fallen behind version.rb
  # sends them to a release that is not this tree.
  def newest_entry
    return 'the CHANGELOG is empty' if shipped.empty?

    return if shipped.first == version

    "its newest entry is #{shipped.first} and version.rb ships #{version}"
  end

  # A tag citing a version with no entry is a version nobody could install, so a reader cannot tell when the method
  # arrived or whether their copy has it.
  def unreleased_tags
    unknown = tags.reject { |named, _| shipped.include?(named) }.uniq
    return if unknown.empty?

    unknown.map { |named, file| "#{named} in #{file}" }.join(', ')
  end

  # Publishing a version RubyGems already carries either replaces a released gem or makes a second gem under one
  # number, and both are the fault the version scheme exists to prevent.
  def published
    return :skipped if skipped?
    return if version.nil?

    published = published_versions
    return if published.empty?

    if published.include?(version)
      "#{version} is already published"
    elsif Gem::Version.new(version) < newest(published)
      "#{version} is below #{newest(published)}, which is already published"
    end
  end

  # A check that was asked for and not run says so, rather than printing ok beside a query nobody made: a reader of the
  # output cannot otherwise tell a version placed among the published ones from one that was never placed. An answer the
  # caller handed over was read, so it is not the skipped one.
  def skipped?
    @offline && @published.nil? && @answer.nil?
  end

  def newest(versions)
    versions.map { |one| Gem::Version.new(one) }.max
  end

  # The name RubyGems publishes this gem under, read from the gemspec so a rename carries the check with it.
  def gem_name
    gemspec = @root.join("#{@root.basename}.gemspec")
    return 'system' unless gemspec.exist?

    File.read(gemspec, :encoding => Encoding::UTF_8)[/s\.name\s*=\s*'([^']+)'/, 1] || 'system'
  end

  # The versions RubyGems publishes under a gem's name, read from the answer it gave or from the query, and the one line
  # a caller reads when this version cannot be placed among them.
  #
  # An answer that is not the list the query asked for refuses rather than passing the release: a name RubyGems has
  # never carried answers 404 with `This rubygem could not be found.` and a zero from curl, and reading that as a list
  # died in the parser after four checks had printed ok.
  module Published
    module_function

    # @param answer [String, nil] what RubyGems answered, or nil to ask it.
    # @param gem_name [String] the name the query is made under.
    # @return [Array<String>] every version it publishes, newest first.
    # @raise [RuntimeError] when the answer cannot be read as that list.
    def versions(answer, gem_name)
      answer ||= query(gem_name)
      listed = parsed(answer)
      unplaced('the answer is not a list of versions', answer) unless listed.is_a?(Array)

      listed.map do |entry|
        number = entry['number'] if entry.is_a?(Hash)
        unplaced('an entry of the answer names no version', entry) if number.nil?

        number
      end
    end

    # What RubyGems answers under this gem's name.
    def query(gem_name)
      output, status = Open3.capture2e('curl', '--silent', '--show-error', '--max-time', '20',
                                       '-H', 'Accept: application/json',
                                       "https://rubygems.org/api/v1/versions/#{gem_name}.json")
      unplaced('the query failed', output) unless status.success?

      output
    end

    # The answer as the value it states, or nil where it states none: the parser's own exception is not one a caller of
    # a release check can act on.
    def parsed(answer)
      JSON.parse(answer)
    rescue JSON::ParserError
      nil
    end

    # The one line a caller reads when this version cannot be placed among the published ones, naming the first line of
    # what came back rather than the exception a parser or a lookup raised.
    def unplaced(why, answer)
      said = answer.to_s.strip.empty? ? 'no answer' : answer.to_s.strip.lines.first.strip
      raise "the RubyGems query failed, so this version cannot be placed among the published ones (#{why}: #{said}). " \
            'Pass --offline to say the query is deliberately skipped, or --published VERSIONS to answer it here.'
    end
  end
end

root = Pathname.new(__dir__).join('..')
offline = false
published = nil
answer_file = nil

begin
  OptionParser.new do |parser|
    parser.banner = 'usage: ruby script/release_check.rb [--offline] [--published VERSIONS] ' \
                    '[--published-answer FILE] [--root DIR]'
    parser.on('--offline', 'check this tree without asking RubyGems') { offline = true }
    parser.on('--root DIR', 'the tree to check') { |dir| root = Pathname.new(dir) }
    parser.on('--published VERSIONS', 'the versions RubyGems already carries, comma separated') do |list|
      published = list.split(/\s*,\s*/)
    end
    parser.on('--published-answer FILE', 'the answer RubyGems gives, read instead of asking') do |path|
      answer_file = path
    end
  end.parse!
rescue OptionParser::ParseError => e
  warn "release_check: #{e.message} (--offline, --published VERSIONS, --published-answer FILE, --root DIR)"
  exit 2
end

unless ARGV.empty?
  warn "release_check: #{ARGV.first} is not an option (--offline, --published VERSIONS, --published-answer FILE, " \
       '--root DIR)'
  exit 2
end

# The answer a caller handed over is read here rather than inside the check: a file this command cannot open is a fault
# of the command line, and says so in the one line an unreadable file is refused with.
answer = begin
  answer_file && Pathname.new(answer_file).read(:encoding => Encoding::UTF_8)
rescue SystemCallError => e
  warn "release_check: #{answer_file} could not be read: #{e.message}"
  exit 2
end

check = ReleaseCheck.new(:root => root, :offline => offline, :published => published, :answer => answer)

begin
  refused = check.run
rescue RuntimeError => e
  warn "refused: the published versions: #{e.message}"
  exit 1
end

if refused.zero?
  puts "releasable: #{check.version}"
  exit 0
end

exit 1
