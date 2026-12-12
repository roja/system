# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

# A job with no `timeout-minutes` inherits GitHub's default of six hours, so a job that wedges is not a slow job: the
# run never reaches a conclusion, the badge on the branch spins, a required job holds the merge, and `hidden.yml` cannot
# read the run at all because it is triggered by a run that has finished. One job here has already run for 99 minutes
# without finishing, which is what its own bound was added for.
#
# The deadline is only useful below a ceiling: a bound of six hours is the default written out, and it ends nothing
# inside the time a reader would notice. Sixty minutes is twice the slowest pass any job here has recorded over twelve
# runs, so a wedge ends inside two runs of what a healthy one takes.
DEADLINE_CEILING = 60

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

  # What is wrong with one job's deadline, or nothing when it is a deadline: the phrase, so the caller can name the
  # file and the job it belongs to.
  def deadline_fault(deadline)
    return 'states no deadline, so it inherits six hours' if deadline.nil?
    unless deadline.is_a?(Integer) && deadline.positive?
      return "states #{deadline.inspect}, which is not a number of minutes"
    end
    return "states #{deadline}, past the #{DEADLINE_CEILING} a wedge is caught inside" if deadline > DEADLINE_CEILING

    nil
  end

  # The faults, one line each, naming the file and the job: no deadline, a deadline that is not a positive number of
  # minutes, and a deadline past the ceiling. Handed the workflows it reads, so an example can plant the fault the
  # instrument is meant to catch and the real files are read through the same method.
  def deadline_faults(carried)
    carried.flat_map do |name, parsed|
      parsed.fetch('jobs').filter_map do |job, body|
        fault = deadline_fault((body || {})['timeout-minutes'])
        "#{name}:#{job} #{fault}" if fault
      end
    end
  end

  it 'is stated by every job, below the ceiling that makes it a deadline rather than the default spelled out' do
    expect(deadline_faults(workflows)).to be_empty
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
end
