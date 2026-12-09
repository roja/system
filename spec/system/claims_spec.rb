# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'json'
require 'open3'
require 'tmpdir'
require 'yaml'

# What the README and the gemspec claim about support is what a caller decides on, and a claim nothing runs is a guess.
# The line the README states is compared with the matrix CI runs, so a platform, a Ruby version or an implementation
# named in the README and not run in CI fails here rather than in a user's application.
# The runner each platform is tested on, named as the workflow names it.
PLATFORMS = {
  'Linux' => 'ubuntu',
  'macOS' => 'macos',
  'Windows' => 'windows'
}.freeze

# The token each implementation's job carries: MRI is the numbered matrix, and another engine is named in the job that
# runs it exactly as RubyGems names it.
IMPLEMENTATIONS = {
  'MRI' => /\bruby-version:\s*'?[\d.]+/,
  'JRuby' => /jruby/i,
  'TruffleRuby' => /truffleruby/i
}.freeze

# The one line a machine can read, which the prose around it then has to agree with:
#   Supported: Ruby 3.1 and later, on Linux, macOS and Windows, on MRI.
SUPPORTED_LINE = /^Supported: Ruby ([\d.]+) and later, on (.+), on ([^.\n]+)\.$/

RSpec.describe 'the support the README and the gemspec claim' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # Both files are UTF-8 by definition, whatever locale the suite runs under.
  def readme
    File.read(root.join('README.md'), :encoding => Encoding::UTF_8)
  end

  def workflow
    File.read(root.join('.github', 'workflows', 'ci.yml'), :encoding => Encoding::UTF_8)
  end

  def jobs
    YAML.safe_load(workflow, :aliases => true).fetch('jobs')
  end

  # YAML reads a bare `on:` as the boolean true, so the triggers are found under either spelling.
  def triggers
    parsed = YAML.safe_load(workflow, :aliases => true)

    parsed['on'] || parsed[true] || {}
  end

  def matrix_rubies
    jobs.values.flat_map { |job| Array(job.dig('strategy', 'matrix', 'ruby')) }
  end

  def matrix_oses
    jobs.values.flat_map { |job| Array(job.dig('strategy', 'matrix', 'os')) }
  end

  def supported
    match = readme.match(SUPPORTED_LINE)
    return unless match

    {
      :ruby => match[1],
      :platforms => match[2].split(/,\s*/).flat_map { |list| list.split(' and ') },
      :implementations => match[3].split(/\s*,\s*|\s+and\s+/)
    }
  end

  it 'states its support in one line, so that the line can be checked against CI' do
    expect(supported).not_to be_nil,
                             'the README states no "Supported: Ruby X and later, on <platforms>, on <engines>." line'
  end

  it 'names only platforms the matrix runs' do
    stated = supported.fetch(:platforms)
    runners = stated.map { |platform| PLATFORMS.fetch(platform) { platform.downcase } }

    expect(PLATFORMS.keys).to include(*stated)
    expect(matrix_oses.join(' ')).to include(*runners)
  end

  it 'names only implementations CI runs' do
    stated = supported.fetch(:implementations)

    stated.each do |implementation|
      token = IMPLEMENTATIONS.fetch(implementation) { /#{implementation}/i }

      expect(workflow).to match(token), "the README names #{implementation} and no job runs it"
    end
  end

  it 'requires the oldest Ruby it names, and the matrix runs that version' do
    floor = supported.fetch(:ruby)
    declared = Gem::Specification.load(root.join('system.gemspec').to_s).required_ruby_version

    expect(declared.to_s).to include(">= #{floor}")
    expect(matrix_rubies).to include(floor)
  end

  # RubyGems shows one link per name and warns on every build that files the same uri under two, so each uri is stated
  # once: the build log is what a release reads, and a warning in it hides the next one.
  it 'files each uri the gemspec states under one name' do
    metadata = Gem::Specification.load(root.join('system.gemspec').to_s).metadata

    expect(metadata.values.uniq).to eq(metadata.values)
  end

  # A platform and an engine named on one line are one claim: the line says a call works on every combination of them,
  # so every combination has to be a job. Two lists that each name what CI runs are not that claim, and a Mac on JRuby
  # answered :darwin with every job green.
  it 'runs every platform on every implementation the line names' do
    stated = supported
    missing = stated.fetch(:platforms).product(stated.fetch(:implementations)) - pairs

    expect(missing).to be_empty, "the README names #{missing.inspect} and no job runs it"
  end

  # The matrix is the proof, and it runs on the commits someone pushed. A Ruby patch release, a runner image that moves
  # a platform tool or a change in what `ruby-version: head` resolves to changes the answer on a tree nobody touched,
  # and the next unrelated pull request is where that is found. A weekly run of the same jobs dates the evidence, so a
  # reader of a green badge can tell how current it is.
  it 'runs the whole job set weekly, so a green badge is dated' do
    schedule = triggers.fetch('schedule') do
      raise 'the workflow runs on no schedule, so nothing re-proves the matrix between commits'
    end

    expect(schedule.length).to eq(1), 'a second schedule proves nothing the first does not, and costs a second run'
    day, month, weekday = schedule.first.fetch('cron').split.last(3)

    expect([day, month]).to eq(%w[* *]), 'the schedule names a day of the month, so it is not a weekly run'
    expect(weekday).to match(/\A[0-7]\z/), "the schedule fires on #{weekday.inspect}, which is not one day of the week"
  end

  # A scheduled run that skips a job proves less than the claim the badge makes: the run has to be this job set, not a
  # subset of it, so nothing may be conditioned on which event started the run.
  it 'leaves no job out of the scheduled run' do
    filtered = jobs.select { |_, job| job.to_s.match?(/event_name|github\.event/) }.keys

    expect(filtered).to be_empty, "CI leaves #{filtered.inspect} out of a scheduled run, so it proves less"
  end

  # And the reader is told, beside the other jobs, that the run repeats: a matrix described as running per commit is a
  # badge read as fresher than it is.
  it 'says beside the other jobs that the matrix runs weekly' do
    prose = readme[/^## Status$(.*?)^## /m, 1]

    expect(prose).to include('weekly')
  end

  # The pairs the workflow runs: the platforms a job's runner names, and the interpreter it sets up. A job whose
  # interpreter is not one the README can name, such as the interpreter under construction, states no pair.
  def pairs
    jobs.values.flat_map do |job|
      implementation = implementation_of(job)

      platforms_of(job).map { |platform| [platform, implementation] } unless implementation.nil?
    end.compact.uniq
  end

  def platforms_of(job)
    runners = Array(job.dig('strategy', 'matrix', 'os'))
    runners = [job['runs-on']] if runners.empty?

    runners.filter_map { |runner| PLATFORMS.find { |_, token| runner.to_s.include?(token) }&.first }
  end

  def implementation_of(job)
    text = job.to_s

    return 'JRuby' if text.match?(/jruby/i)
    return 'TruffleRuby' if text.match?(/truffleruby/i)
    return 'MRI' unless Array(job.dig('strategy', 'matrix', 'ruby')).empty?

    nil
  end

  # The prose above the line is where an engine gets claimed by accident: 1.0 dropped the import that made JRuby work,
  # so "cross-implementation" was a promise nothing ran.
  it 'claims nothing in its prose that the support line does not state' do
    # The support line itself is the claim being checked, so it comes out of the prose before the words in it are read
    # as prose.
    prose = [readme[/^## About$(.*?)^## /m, 1], readme[/^## Status$(.*?)^## /m, 1]].join.sub(SUPPORTED_LINE, '')
    claimed = %w[JRuby TruffleRuby mruby rubinius cross-implementation].select { |word| prose.include?(word) }

    expect(claimed).to be_empty
  end

  # A gemspec that cannot be read is one whose claims nothing here can see: Gem::Specification.load answers nil and
  # every example above fails with a NoMethodError rather than a finding. It reads its file list through the git
  # command, and a host without one is a host where the gem then ships nothing.
  it 'can be read on a host with no git command' do
    script = <<~RUBY
      require 'json'
      spec = Gem::Specification.load('system.gemspec')
      abort 'the gemspec answered nothing' unless spec
      globbed = Dir.glob('{lib/**/*,LICENSE,README.md}').select { |path| File.file?(path) }
      print JSON.generate([spec.version.to_s, spec.files.size, globbed.size])
    RUBY
    output, status = InlineScript.run(script, :environment => { 'PATH' => '' }, :chdir => root.to_s)

    expect(status).to be_success, output

    # An interpreter on a host with nothing on its path still prints what it has to say, so the answer is the line the
    # example asked for rather than whatever else arrived.
    answered = output.lines.find { |line| line.start_with?('[') }
    expect(answered).not_to be_nil, output

    released, files, globbed = JSON.parse(answered)
    expect(released).to eq(System::VERSION)
    expect(files).to eq(globbed), "the gemspec listed #{files} files where the glob sees #{globbed}"
    expect(files).to be > 0
  end

  # The example above asks the fallback whether it is the glob it says it is, which is true of a glob that leaves a file
  # out. A host with no git command is not the only place that route runs: a tree unpacked from a source archive is read
  # the same way, which is how somebody building a gem from a download meets it. So this asks both routes the same
  # question on one tree with a dotfile planted under `lib/`, where the two disagree and nothing else does.
  it 'ships the same files whether a git command answers or not' do
    skip 'this host has no git command, which is the route being compared' unless git?

    Dir.mktmpdir('gemspec-routes') do |directory|
      tree = Pathname.new(directory).expand_path.join('tree')
      FileUtils.mkdir_p(tree)
      %w[system.gemspec lib LICENSE README.md].each { |name| FileUtils.cp_r(root.join(name), tree.join(name)) }
      FileUtils.touch(tree.join('lib', 'system', '.keep'))
      repository(tree)

      tracked = shipped(tree, ENV.fetch('PATH', ''))
      fallback = shipped(tree, '')

      # The git route is the truth here, since it lists what the repository holds. Were it to answer nothing, the
      # comparison below would hold for the wrong reason, on a tree where both routes are the fallback.
      expect(tracked).to include('lib/system/.keep'), 'git listed no dotfile, so this example compared nothing'
      expect(fallback).to match_array(tracked)
    end
  end

  # Whether this host can be asked the git route at all. The container and Alpine jobs run the suite in images with no
  # git, where the fallback is the only route there is and this example has nothing to hold it against.
  def git?
    _output, status = Open3.capture2e('git', '--version')
    status.success?
  rescue SystemCallError
    false
  end

  # A copy of the tree, made a repository so the git route has an index to answer from.
  def repository(tree)
    [%w[init --quiet], %w[add --all]].each do |command|
      output, status = Open3.capture2e('git', *command, :chdir => tree.to_s)
      expect(status).to be_success, "git #{command.first} failed: #{output}"
    end
  end

  # The files the gemspec ships when a host with this PATH reads it.
  def shipped(tree, path)
    script = <<~RUBY
      require 'json'
      spec = Gem::Specification.load('system.gemspec')
      abort 'the gemspec answered nothing' unless spec
      print JSON.generate(spec.files)
    RUBY
    output, status = InlineScript.run(script, :environment => { 'PATH' => path }, :chdir => tree.to_s)

    expect(status).to be_success, output

    # An interpreter on a host with nothing on its path still prints what it has to say, so the answer is the line the
    # example asked for rather than whatever else arrived.
    answered = output.lines.find { |line| line.start_with?('[') }
    expect(answered).not_to be_nil, output

    JSON.parse(answered)
  end

  # "Pure Ruby, no native code, and nothing to install beside it" is three claims, and each of them is read off the
  # gemspec a caller installs.
  it 'installs nothing beside itself and compiles nothing' do
    specification = Gem::Specification.load(root.join('system.gemspec').to_s)

    expect(specification.runtime_dependencies).to be_empty
    expect(specification.extensions).to be_empty
    expect(specification.files.grep(/\.(c|h|so|bundle|dll)\z/)).to be_empty
  end

  # The licence the gemspec and the README state is the file the gem ships, under the name RubyGems reads.
  it 'ships the licence it declares' do
    specification = Gem::Specification.load(root.join('system.gemspec').to_s)

    expect(specification.license).to eq('MIT')
    expect(specification.files).to include('LICENSE')
  end
end
