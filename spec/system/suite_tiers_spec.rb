# frozen_string_literal: true

require 'spec_helper'

# The suite holds two tiers, and `spec_helper.rb` says what each is for: the fast tier is the loop a contributor runs
# between edits, and `SPEC_TIERS=fast,slow bundle exec rspec` is everything CI runs, the checks that build a gem,
# install it, or start a script under `script/` being the slow ones. A step that runs the whole suite and names no tier
# runs the fast one alone: 471 examples where both tiers answer 636, so 165 checks are skipped, the run concludes
# `success`, and the cell's claim to have run what the suite holds is false.
#
# Every suite-running step in `.github/workflows/` states both tiers today, in one of two forms, and that is what makes
# the rule the repository's own rather than one this check invents: `ci.yml`'s `test` and `head` steps state it in an
# `env:` block, the `locale` steps and the two container cells state it in the command, the FreeBSD cell states it in
# the script a virtual machine is handed, and the three JRuby cells state it in an `env:` block of their own. A step
# added later is held without this file being edited, since what is read is every workflow in the directory and every
# step of it.
#
# A step that names one spec file is left alone: `mruby`'s `rspec spec/system/mruby_answers_spec.rb` runs the example
# that needs an interpreter built on the host, which is a run that describes itself rather than the suite.

# The fault a step that names no tier leaves, and the one a step naming a single tier leaves: both end with a tier that
# never ran, and the second is the fault that reads like an answer.
NO_TIER = 'states no tier, so the job runs the fast tier alone and the slow tier is not run at all'
ONE_TIER = 'names one tier, so the other tier is not run at all'

# The tiers this suite holds, as `spec_helper.rb` reads them.
TIERS = %w[fast slow].freeze

RSpec.describe 'the tiers every job that runs the suite runs' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # The script a step runs: the `run:` of an ordinary step, or the `run:` a virtual-machine action is handed in `with:`,
  # which is how the FreeBSD cell runs the suite.
  def script(step)
    inner = step['with'].is_a?(Hash) ? step['with']['run'].to_s : ''

    [step['run'].to_s, inner].join("\n").strip
  end

  # The commands that script holds, split where a shell would start another one: a step that installs the gem and then
  # runs the suite is two commands, and only the second runs it. The quoting of a `sh -c` string is taken off, since a
  # command inside it is still a command.
  def commands(step)
    script(step).split(/&&|;|\n|\|/).map { |text| text.delete(%q('"`)) }.map(&:strip).reject(&:empty?)
  end

  # Whether one command runs the suite. `gem install rspec` names the gem rather than running it, and a host that
  # carries the interpreter by path runs it as `/usr/local/bin/rspec`, so the word is read wherever it stands.
  def runs_suite?(command)
    command.gsub(/gem install\s+\S*rspec/, '').match?(%r{(\A|\s|/)rspec(\s|\z)})
  end

  # A step whose command runs the whole suite and names no single spec file, which is the run that describes itself.
  def suite_step?(step)
    commands(step).any? { |command| runs_suite?(command) } && !script(step).match?(/rspec\s+\S*_spec\.rb/)
  end

  # The tiers a step names, wherever it names them: its own `env:` block, or the environment stated in the command,
  # which is how the container cells, the `locale` steps and the FreeBSD script pass it.
  def stated_tiers(step)
    env = step['env'].is_a?(Hash) ? step['env'].fetch('SPEC_TIERS', '').to_s : ''
    inline = script(step).scan(/SPEC_TIERS\s*[=:]\s*['"]?([\w,]+)/).flatten

    [env, *inline].flat_map { |text| text.split(',') }.map(&:strip).reject(&:empty?)
  end

  # The faults one step leaves, in the order they would be read.
  def step_faults(step)
    stated = stated_tiers(step)
    return [NO_TIER] if stated.empty?
    return [ONE_TIER] unless TIERS.all? { |tier| stated.include?(tier) }

    []
  end

  # The faults one job's steps leave, each line prefixed by the file and the job whose step it is: a fault that named
  # neither would leave a reader to open five files and read every step of each.
  def job_faults(file, job, body)
    steps = ((body || {})['steps'] || []).select { |step| step.is_a?(Hash) && suite_step?(step) }

    steps.flat_map { |step| step_faults(step).map { |fault| "#{file}:#{job} #{fault}" } }
  end

  # The faults every workflow leaves, read from every file in the directory rather than from the ones that broke.
  def tier_faults(carried)
    carried.flat_map do |file, document|
      (document['jobs'] || {}).flat_map { |job, body| job_faults(file, job, body) }
    end
  end

  # The repository's own directory, read through the reader every rule here shares.
  it 'states both tiers at every step that runs the suite' do
    expect(tier_faults(Workflows.carried(root))).to be_empty
  end

  # The fault that happened here, in the form a workflow shows it: a job running the suite and saying nothing about the
  # tiers, beside one that states them in an `env:` block and one that states them in the command. Only the first is
  # named, so a fault points at the job to open rather than at the directory to search.
  it 'names the job that runs the suite and states no tier, and only that one' do
    told = { 'run' => 'bundle exec rspec', 'env' => { 'SPEC_TIERS' => 'fast,slow' } }
    planted = {
      'quiet.yml' => { 'jobs' => { 'reads' => { 'steps' => [{ 'run' => 'bundle exec rspec' }] } } },
      'told.yml' => { 'jobs' => { 'reads' => { 'steps' => [told] } } },
      'inline.yml' => { 'jobs' => { 'reads' => { 'steps' => [{ 'run' => 'SPEC_TIERS=fast,slow rspec spec' }] } } }
    }

    expect(tier_faults(planted)).to eq(["quiet.yml:reads #{NO_TIER}"])
  end

  # The near miss: a step that states a tier, which reads like an answer and drops the same examples. A cell running
  # the fast tier alone is the default written down, so it is refused in both forms it is written in.
  it 'names a job that states one tier, in the env block and in the command' do
    each = { 'jobs' => { 'reads' => { 'steps' => [{ 'run' => 'bundle exec rspec',
                                                    'env' => { 'SPEC_TIERS' => 'fast' } }] } } }
    inline = { 'jobs' => { 'reads' => { 'steps' => [{ 'run' => 'SPEC_TIERS=slow rspec spec' }] } } }

    expect(tier_faults('one.yml' => each)).to eq(["one.yml:reads #{ONE_TIER}"])
    expect(tier_faults('two.yml' => inline)).to eq(["two.yml:reads #{ONE_TIER}"])
  end

  # The steps this rule is not about, each of which states no tier and must go unnamed: one naming a spec file, which
  # is the run that describes itself; one installing the gem beside the step that runs it; one that runs no `rspec` at
  # all, which is every check in `script/`.
  it 'leaves a single spec file, an install and a step that runs no rspec alone' do
    steps = [{ 'run' => 'rspec spec/system/mruby_answers_spec.rb' },
             { 'run' => 'gem install rspec --no-document' },
             { 'run' => 'ruby script/size_check.rb' }]
    planted = { 'named.yml' => { 'jobs' => { 'mruby' => { 'steps' => steps } } } }

    expect(tier_faults(planted)).to be_empty
  end

  # A host that carries rspec by path, inside the script a virtual-machine action is handed: the FreeBSD cell's own
  # shape, and the one an ordinary `run:` would have missed while concluding success about a file it never read.
  it 'reads the script a virtual-machine action is handed, and a command the host carries by path' do
    step = { 'uses' => 'vmactions/freebsd-vm@v1', 'with' => { 'run' => '$ruby /usr/local/bin/rspec spec' } }
    planted = { 'vm.yml' => { 'jobs' => { 'bsd' => { 'steps' => [step] } } } }

    expect(tier_faults(planted)).to eq(["vm.yml:bsd #{NO_TIER}"])
  end
end
