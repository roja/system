# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

# A job with no `timeout-minutes` inherits GitHub's default of six hours, so a job that wedges is not a slow job: the
# run never reaches a conclusion, the badge on the branch spins, a required job holds the merge, and `hidden.yml` cannot
# read the run at all because it is triggered by a run that has finished. One job here has already run for 99 minutes
# without finishing, which is what its own bound was added for.
#
# The deadline is only useful below a ceiling: a bound of six hours is the default written out, and it ends nothing
# inside the time a reader would notice. Sixty minutes was twice the slowest pass any job here had recorded over twelve
# runs, and it stays as the largest bound that still ends a wedge inside two healthy passes. A pass past thirty minutes
# makes the rule below and this ceiling unsatisfiable by any number, and that is the signal to revisit the ceiling or
# the job rather than to guess a figure: the longest pass here is twenty-five minutes, five short of it.
DEADLINE_CEILING = 60

# The slowest pass each long job has recorded, in seconds, with the run that answers it: a bound is twice its own
# job's figure, rounded up to five minutes and never below ten, and a bound under that figure is the fault that was
# closed here by moving one from fifteen to thirty. Read from a run's own `started_at` to its `completed_at`,
# on run 50609454320 at `1089ae6`, where every job passed. Every other job takes under three minutes and states ten,
# which is more than twice that; a job that grows past it is a job to add here.
RECORDED_PASSES = {
  ['ci.yml', 'test'] => { :seconds => 399, :run => 50_609_454_320 },
  ['ci.yml', 'jruby'] => { :seconds => 770, :run => 50_609_454_320 },
  ['ci.yml', 'jruby-macos'] => { :seconds => 629, :run => 50_609_454_320 },
  ['ci.yml', 'jruby-windows'] => { :seconds => 1_502, :run => 50_609_454_320 }
}.freeze

RSpec.describe 'the deadline every job states' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # Every workflow this repository carries, by file name, so a job moving beside another one is still read.
  def workflows
    @workflows ||= root.join('.github', 'workflows').glob('*.yml').sort.to_h do |path|
      [path.basename.to_s, YAML.safe_load(File.read(path, :encoding => Encoding::UTF_8), :aliases => true)]
    end
  end

  # A pass in the words the workflow's own comments use, so a fault reads like the figure beside it.
  def in_words(seconds)
    minutes, rest = seconds.divmod(60)
    return "#{minutes} minutes" if rest.zero?

    "#{minutes} minutes #{rest} seconds"
  end

  # The bound a pass asks for: twice the pass, rounded up to five minutes and never below ten, which is the rule
  # `ci.yml` states over its own bounds. Rounded here rather than compared exactly, so the check asks for the figure the
  # rule derives instead of one a minute above it.
  def bound_asked_for(seconds)
    [((seconds * 2) / 300.0).ceil * 5, 10].max
  end

  # What is wrong with one job's deadline, or nothing when it is a deadline: the phrase, so the caller can name the
  # file and the job it belongs to. A job whose slowest pass is on record is held to the bound that pass asks for as
  # well, because a bound a healthy pass can reach ends a working run rather than a wedged one.
  def deadline_fault(deadline, recorded = nil)
    return 'states no deadline, so it inherits six hours' if deadline.nil?
    unless deadline.is_a?(Integer) && deadline.positive?
      return "states #{deadline.inspect}, which is not a number of minutes"
    end
    return "states #{deadline}, past the #{DEADLINE_CEILING} a wedge is caught inside" if deadline > DEADLINE_CEILING

    if recorded
      asked = bound_asked_for(recorded.fetch(:seconds))
      if deadline < asked
        return "states #{deadline}, under the #{asked} its #{in_words(recorded.fetch(:seconds))} pass asks for " \
               "(run #{recorded.fetch(:run)})"
      end
    end

    nil
  end

  # The faults, one line each, naming the file and the job: no deadline, a deadline that is not a positive number of
  # minutes, a deadline past the ceiling, and a deadline under the bound its job's pass asks for. Handed the workflows
  # it reads, so an example can plant the fault the instrument is meant to catch and the real files are read through
  # the same method.
  def deadline_faults(carried, passes = {})
    carried.flat_map do |name, parsed|
      parsed.fetch('jobs').filter_map do |job, body|
        fault = deadline_fault((body || {})['timeout-minutes'], passes[[name, job]])
        "#{name}:#{job} #{fault}" if fault
      end
    end
  end

  it 'is stated by every job, above twice the pass that job took and below the ceiling' do
    expect(deadline_faults(workflows, RECORDED_PASSES)).to be_empty
  end

  # The fault that happened here: one job bounded, one not, in the same document.
  it 'names a job with no deadline and says nothing about one that has it' do
    planted = { 'planted.yml' => { 'jobs' => { 'bounded' => { 'timeout-minutes' => 10 },
                                               'wedged' => { 'steps' => [] } } } }

    expect(deadline_faults(planted)).to eq(['planted.yml:wedged states no deadline, so it inherits six hours'])
  end

  it 'is silent when every job states a deadline inside the ceiling' do
    planted = { 'planted.yml' => { 'jobs' => { 'bounded' => { 'timeout-minutes' => 10 },
                                               'also-bounded' => { 'timeout-minutes' => 60 } } } }

    expect(deadline_faults(planted)).to be_empty
  end

  it 'names a deadline that is past the ceiling, a word, and a zero' do
    planted = { 'planted.yml' => { 'jobs' => { 'absurd' => { 'timeout-minutes' => 360 },
                                               'wordy' => { 'timeout-minutes' => 'ten' },
                                               'zero' => { 'timeout-minutes' => 0 } } } }

    expect(deadline_faults(planted)).to eq(
      [
        'planted.yml:absurd states 360, past the 60 a wedge is caught inside',
        'planted.yml:wordy states "ten", which is not a number of minutes',
        'planted.yml:zero states 0, which is not a number of minutes'
      ]
    )
  end

  # The fault that happened here: a bound a healthy pass could reach, so a slow runner was cancelled and did no work.
  # Fifty-one is the figure that tells this rule from a plain doubling, which would let it through.
  it 'names a bound under the one its job pass asks for, and is silent at that bound' do
    passes = { ['planted.yml', 'slow'] => { :seconds => 1_502, :run => 50_609_454_320 } }
    under = { 'planted.yml' => { 'jobs' => { 'slow' => { 'timeout-minutes' => 51 } } } }
    fault = 'planted.yml:slow states 51, under the 55 its 25 minutes 2 seconds pass asks for (run 50609454320)'

    expect(deadline_faults(under, passes)).to eq([fault])

    at_the_bound = { 'planted.yml' => { 'jobs' => { 'slow' => { 'timeout-minutes' => 55 } } } }

    expect(deadline_faults(at_the_bound, passes)).to be_empty
  end

  # The record is what the rule reads, so a key that names no job is the rule switched off by a rename, and an empty
  # table is the rule gone while the suite stays green.
  it 'holds a pass only for a job this repository carries, and carries at least one' do
    named = workflows.flat_map { |name, parsed| parsed.fetch('jobs').keys.map { |job| [name, job] } }

    expect(RECORDED_PASSES).not_to be_empty
    expect(RECORDED_PASSES.keys - named).to be_empty
  end
end
