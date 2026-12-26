# frozen_string_literal: true

require 'spec_helper'

# The population paragraph `docs/evidence.md` carries: what the matrix figure counts, what it leaves out and why.
#
# #223 added it because the figure named no population and a reader could not tell what 100 per cent was 100 per cent
# of, and #224 holds the sentence beside it to the same scope. Nothing held the paragraph itself, so it can lose a job
# or gain a name no job carries with every test green, which is what this file reads.
#
# Two things are read rather than trusted. The count is the product of the matrix's own two lists, so a cell cannot be
# added without the figure moving. And every job that runs the whole suite is either one of those cells or named in the
# paragraph, so a job that runs the same examples under another interpreter or locale cannot sit outside a figure that
# claims to say what it leaves out.
#
# The claim sentence the README renders beside the figure is read the same way. It says what the figure is a figure of,
# and a sentence whose scope is not the matrix's is a reader told one thing and shown another: "every system CI runs"
# covers the FreeBSD job, which is evidence for the code and no cell in the count. So the systems the sentence names
# and the count it states are held to the matrix here, beside the paragraph that states the same population.

# The word a reader knows each runner by, which is what the sentence names where the matrix names an image.
SYSTEMS = {
  'ubuntu' => 'Linux',
  'macos' => 'macOS',
  'windows' => 'Windows'
}.freeze

# The rendered claim, as the README carries it: the claim's title, then the sentence beside it.
CLAIM = /^- \*\*the right answer on every supported OS and Ruby\*\*: (.*)$/

# The words the page names each job by, for the jobs that run the whole suite without being one of the cells. A job
# missing from here is a fault of its own rather than an exemption, so a job added to a workflow is reported until
# someone gives it words the paragraph can carry.
NAMED = {
  'alpine' => 'Alpine',
  'container' => 'container',
  'freebsd' => 'FreeBSD',
  'head' => 'Ruby head',
  'jruby' => 'JRuby',
  'jruby-macos' => 'JRuby on macOS',
  'jruby-windows' => 'JRuby on Windows',
  'locale' => 'locale',
  'windows-arm-x64' => 'An x64 Ruby on Windows on Arm'
}.freeze

RSpec.describe 'the population the evidence page states' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # Both files are UTF-8 by definition, whatever locale the suite runs under.
  def page
    @page ||= File.read(root.join('docs', 'evidence.md'), :encoding => Encoding::UTF_8)
  end

  # The file the sentence is rendered into, which is the one a reader installs.
  def readme
    @readme ||= File.read(root.join('README.md'), :encoding => Encoding::UTF_8)
  end

  # The sentence the README carries beside the claim's title, as the systems it names and the count it states.
  def claim(text = readme)
    stated = text[CLAIM, 1]
    return if stated.nil?

    counted = stated.match(/(\d+) cells/)
    {
      :systems => SYSTEMS.values.select { |system| stated.include?(system) },
      :counted => counted ? counted[1].to_i : nil,
      :text => stated
    }
  end

  # The faults the sentence leaves against the matrix, in the order a reader would meet them. The systems are read by a
  # reader's word rather than a runner's, and the count is the matrix's own product, so the sentence states a
  # population the workflows answer rather than one the sentence assumes.
  def claim_faults(text = readme, carried = workflows)
    stated = claim(text)
    cells = matrix(carried)
    return ['states no sentence beside the right-answer claim, so nothing says what the figure covers'] if stated.nil?
    return ['carries no job stating both an `os` and a `ruby` matrix, so there are no cells to count'] if cells.nil?

    claim_systems_fault(stated, cells) + claim_count_fault(stated, cells) + claim_scope_fault(stated, cells)
  end

  def claim_systems_fault(stated, cells)
    expected = cells['os'].map do |runner|
      SYSTEMS.find { |token, _| runner.start_with?(token) }&.last || runner
    end
    return [] if stated[:systems].sort == expected.sort

    ["names #{stated[:systems].sort.join(', ')} and the matrix runs #{expected.sort.join(', ')}"]
  end

  def claim_count_fault(stated, cells)
    product = cells['os'].length * cells['ruby'].length
    return [] if stated[:counted] == product

    ["states #{stated[:counted].inspect} cells, where the matrix runs #{cells['os'].length} platforms on " \
     "#{cells['ruby'].length} Rubies, which is #{product}"]
  end

  # A phrase the page uses for a job it leaves out may not stand in the sentence: a sentence naming the three systems
  # and FreeBSD would pass the set comparison above, since FreeBSD is no runner in the matrix.
  def claim_scope_fault(stated, _cells)
    NAMED.values.filter_map do |words|
      next unless stated[:text].include?(words)

      "names #{words}, which the page leaves out of the figure as a job rather than a cell"
    end
  end

  def workflows
    @workflows ||= Workflows.carried(root)
  end

  # Every job this repository runs, by the id a reader of the workflow would name it by, which is what a fault here has
  # to print: a display name is a sentence and an id is what `0` scrolls to.
  def jobs(carried = workflows)
    carried.flat_map { |file, parsed| parsed.fetch('jobs').map { |id, job| ["#{file}:#{id}", job] } }.to_h
  end

  # Every command a job runs: its own `run:` steps, and the `run:` a virtual-machine action is handed in `with:`, which
  # is how the FreeBSD cell starts the suite.
  def commands(job)
    (job['steps'] || []).map { |step| [step['run'], step.dig('with', 'run')].compact.join("\n") }
                        .flat_map { |script| script.split(/&&|;|\n|\|/) }
                        .map { |command| command.gsub(/gem install\s+\S*rspec/, '').strip }
  end

  # Whether a job runs the whole suite. `rspec spec` runs it, `gem install rspec` does not, and a step that names one
  # spec file describes itself rather than the suite, which is `mruby`'s own example.
  def whole_suite?(job)
    commands(job).any? { |command| command.match?(%r{(\A|\s|/)rspec(\s|\z)}) } &&
      commands(job).none? { |command| command.match?(/rspec\s+\S*_spec\.rb/) }
  end

  # The job whose matrix is the figure, and the two lists it states.
  def matrix(carried = workflows)
    jobs(carried).each_value do |job|
      stated = job.dig('strategy', 'matrix') || {}
      return stated if stated['os'] && stated['ruby']
    end
    nil
  end

  # Whether a job is one of the cells: a job stating both lists, which is the figure rather than an exclusion.
  def cell?(job)
    stated = job.dig('strategy', 'matrix') || {}
    stated.key?('os') && stated.key?('ruby')
  end

  # The paragraph, as the readings it carries: the cells it counts, the systems and Ruby range it names, and the
  # sentence after `Left out of that count, and why:`.
  def population(text)
    paragraph = text[/^Population: (.*?)(?=\n\n|\z)/m, 1]
    return if paragraph.nil?

    counted = paragraph.match(/(\d+) of (\d+) cells/)
    range = paragraph.match(/on Ruby (\d+\.\d+) to (\d+\.\d+)/)
    {
      :counted => counted ? counted.captures.map(&:to_i) : [],
      :systems => paragraph.scan(/`([a-z]+-latest)`/).flatten,
      :range => range ? range.captures.map { |version| Gem::Version.new(version) } : [],
      :left_out => paragraph[/Left out of that count, and why: (.*)\z/m, 1].to_s
    }
  end

  # The faults the paragraph leaves against the workflows, one line each, in the order a reader would meet them. Handed
  # the text and the workflows it reads, so an example can plant the fault this is meant to catch and the real page is
  # read through the same method.
  def faults(text = page, carried = workflows)
    stated = population(text)
    cells = matrix(carried)
    return ['states no `Population:` paragraph, so the figure names no population to check'] if stated.nil?
    return ['carries no job stating both an `os` and a `ruby` matrix, so there are no cells to count'] if cells.nil?

    counted_faults(stated, cells) + named_faults(stated, carried)
  end

  def counted_faults(stated, cells)
    count_fault(stated, cells) + systems_fault(stated, cells) + range_fault(cells, stated)
  end

  def count_fault(stated, cells)
    product = cells['os'].length * cells['ruby'].length
    return [] if stated[:counted] == [product, product]

    ["counts #{stated[:counted].join(' of ')} cells, where the matrix runs #{cells['os'].length} platforms on " \
     "#{cells['ruby'].length} Rubies, which is #{product}"]
  end

  def systems_fault(stated, cells)
    return [] if stated[:systems].sort == cells['os'].sort

    ["names #{stated[:systems].sort.join(', ')} and the matrix runs #{cells['os'].sort.join(', ')}"]
  end

  def range_fault(cells, stated)
    oldest, newest = cells['ruby'].map { |version| Gem::Version.new(version) }.minmax
    return [] if stated[:range] == [oldest, newest]

    ["states the range #{stated[:range].join(' to ')}, where the matrix runs #{oldest} to #{newest}"]
  end

  # A job this file has no words for is named rather than passed over, and a job whose words the paragraph does not
  # carry is the fault the paragraph exists to avoid.
  def named_faults(stated, carried)
    unknown = whole_suite_ids(carried).reject { |entry| NAMED.key?(entry.split(':').last) }
    unknown.map { |entry| unworded(entry) } + unnamed_faults(stated, carried)
  end

  def unworded(entry)
    "carries #{entry}, which runs the whole suite and is no cell, and this rule has no words for it"
  end

  # The paragraph is read once, longest phrase first, and each phrase it carries is struck out before the next is
  # looked for: `JRuby on Windows` is two jobs' worth of words on its own, so the two jobs that share a word with it are
  # looked for in what is left rather than in the whole sentence.
  def unnamed_faults(stated, carried)
    left = stated[:left_out].dup
    whole_suite_ids(carried).sort_by { |entry| -NAMED.fetch(entry.split(':').last, '').length }
                            .filter_map { |entry| unnamed_fault(entry, left) }
  end

  # One job's words, struck out of the copy as they are found, so a phrase already used for one job cannot stand for the
  # one beside it that shares a word with it.
  def unnamed_fault(entry, left)
    words = NAMED[entry.split(':').last]
    return nil if words.nil? || left.sub!(/(?i)#{Regexp.escape(words)}/, ' ')

    "leaves #{entry} out of the paragraph, which runs the whole suite and is no cell"
  end

  # The jobs that run the whole suite and are not one of the cells, by file and id.
  def whole_suite_ids(carried = workflows)
    whole_suite_jobs(carried).reject { |_, job| cell?(job) }.map { |id, _| id }
  end

  def whole_suite_jobs(carried = workflows)
    jobs(carried).select { |_, job| whole_suite?(job) }
  end

  it 'states the count, the systems, the range and the exclusions the workflows answer' do
    expect(faults).to be_empty, faults.join("\n")
  end

  # The reading #223 was filed for: a figure whose population is not what the matrix runs.
  it 'refuses a count the matrix does not run' do
    expect(faults(Plant.plant(page, '15 of 15 cells', '12 of 12 cells')))
      .to include(a_string_matching(/counts 12 of 12/))
  end

  it 'refuses a system the matrix does not run' do
    planted = Plant.plant(page, '`windows-latest`', '``')
    expect(faults(planted)).to include(a_string_matching(/names macos-latest, ubuntu-latest/))
  end

  it 'refuses a Ruby range whose ends are not the matrix oldest and newest' do
    expect(faults(Plant.plant(page, 'Ruby 3.1 to 4.0', 'Ruby 3.1 to 3.9')))
      .to include(a_string_matching(/3\.1 to 3\.9/))
  end

  # One job at a time, so a paragraph that loses a clause is reported for the job it lost rather than as a paragraph
  # that reads differently.
  it 'refuses a job the paragraph stops naming' do
    expect(faults(Plant.plant(page, '`Ruby head` and ', ''))).to include(a_string_matching(/head out of the paragraph/))
  end

  # The pair that shares a word: the macOS job's phrase is struck out first, and the Linux job is still owed its own.
  it 'refuses the job whose words the other one carried' do
    planted = Plant.plant(page, '`JRuby` on Linux and `JRuby on macOS`', '`JRuby on macOS`')
    expect(faults(planted)).to include(a_string_matching(/ci\.yml:jruby out of the paragraph/))
  end

  it 'refuses a job it has no words for rather than passing over it' do
    planted = Workflows.carried(root).to_h do |file, parsed|
      extra = parsed['jobs'].merge('gcc' => { 'steps' => [{ 'run' => 'bundle exec rspec' }] })
      [file, parsed.merge('jobs' => extra)]
    end
    expect(faults(page, planted)).to include(a_string_matching(/ci\.yml:gcc, which runs the whole suite/))
  end

  it 'refuses a page that states no population at all' do
    expect(faults(page.sub(/^Population:.*?(?=\n\n)/m, ''))).to include(a_string_matching(/no `Population:`/))
  end

  # The words sound like jobs, and a sentence read by nobody keeps a name the workflows dropped: the ids are read from
  # every workflow the repository carries rather than from `ci.yml` alone.
  it 'reads every workflow the repository carries, not only the one that runs the matrix' do
    expect(whole_suite_ids).to include('ci.yml:locale', 'ci.yml:jruby', 'ci.yml:jruby-macos')
    expect(jobs.keys).to include('ci.yml:freebsd')
  end

  it 'states the scope of the figure the sentence beside it renders' do
    expect(claim_faults).to be_empty, claim_faults.join("\n")
  end

  it 'refuses a sentence that names no system the matrix runs' do
    planted = Plant.plant(readme, 'on Linux, macOS and Windows, in each of the 15 cells CI runs', 'on every system')
    expect(claim_faults(planted)).to include(a_string_matching(/names  and the matrix runs Linux, Windows, macOS/))
  end

  it 'refuses a sentence whose count the matrix does not run' do
    expect(claim_faults(Plant.plant(readme, 'the 15 cells', 'the 12 cells')))
      .to include(a_string_matching(/states 12 cells/))
  end

  # The phrase a reader would carry over from the page's exclusions: FreeBSD runs the suite and is no cell in it.
  it 'refuses a sentence naming a job the page leaves out of the figure' do
    planted = Plant.plant(readme, 'in each of the 15 cells CI runs', 'in each of the 15 cells CI runs, FreeBSD too')
    expect(claim_faults(planted)).to include(a_string_matching(/names FreeBSD/))
  end
end
