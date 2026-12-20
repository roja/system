# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'

# The pending list, and the hosts whose steps ask for it.
#
# `QuietFormatter` prints the count of pending examples and, unless a step asks, nothing about which examples they were.
# On a runner's own host that is enough: the ten to twenty-four skips there are a platform predicate deciding, and the
# guard says which. A container or a virtual machine is the other case. Alpine skips 45 examples against Ubuntu's 10 and
# FreeBSD 48, and no figure this project states says which examples those were: #233's card splits the difference
# between a platform predicate and a tool's answer by reading the guards, and the one measurement of that half moved
# three examples where the split counts 37. The list is what would settle it, and every run that could carry it has
# thrown it away.
#
# So a step runs the suite somewhere other than the runner's own host states `SPEC_PENDING_LIST`, and the formatter
# prints the list for it. The two halves are held here: the child run that shows what the variable does to a run's
# output, and the rule over the workflow directory that keeps the variable on the three steps that need it.
#
# A step that runs the whole suite is one whose command runs `rspec` and names no single spec file: `mruby`'s own
# example describes itself, and `script/`'s checks run no rspec at all. A step that runs it somewhere else is one whose
# commands pass through `docker run`, or one handed to a virtual-machine action.

# The fault a step leaves when it runs the suite in a container or a virtual machine and states no list.
NO_LIST = 'runs the suite on a host this project does not claim, and states no SPEC_PENDING_LIST, so the examples ' \
          'that skipped there are thrown away with the count'

RSpec.describe 'the pending list every host that is not a runner keeps' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # The script a step runs: the `run:` of an ordinary step, or the `run:` a virtual-machine action is handed in `with:`.
  def script(step)
    inner = step['with'].is_a?(Hash) ? step['with']['run'].to_s : ''

    [step['run'].to_s, inner].join("\n").strip
  end

  # The commands that script holds, split where a shell would start another one, with the quoting taken off.
  def commands(step)
    script(step).split(/&&|;|\n|\|/).map { |text| text.delete(%q('"`)) }.map(&:strip).reject(&:empty?)
  end

  # Whether one command runs the suite: `gem install rspec` names the gem rather than running it, and a host that
  # carries the interpreter by path runs it as `/usr/local/bin/rspec`.
  def runs_suite?(command)
    command.gsub(/gem install\s+\S*rspec/, '').match?(%r{(\A|\s|/)rspec(\s|\z)})
  end

  # A step that runs the whole suite and names no single spec file.
  def suite_step?(step)
    commands(step).any? { |command| runs_suite?(command) } && !script(step).match?(/rspec\s+\S*_spec\.rb/)
  end

  # Whether the step runs the suite somewhere other than the runner's own host: through `docker run`, or handed to a
  # virtual-machine action.
  def elsewhere?(step)
    script(step).match?(/docker\s+run/) || step['uses'].to_s.start_with?('vmactions/')
  end

  # Whether the step asks for the list, in its own `env:` block or in the command, which is how a container cell and a
  # virtual machine's script pass it.
  def states_list?(step)
    env = step['env'].is_a?(Hash) ? step['env'].fetch('SPEC_PENDING_LIST', '').to_s : ''

    env.empty? ? script(step).match?(/SPEC_PENDING_LIST\s*[=:]\s*['"]?\w/) : true
  end

  # Every job in the directory, as the file it is in, its name and its steps: read from every workflow rather than from
  # the ones that broke, so a job added later is held without this file being edited.
  def jobs(carried)
    carried.flat_map do |file, document|
      (document['jobs'] || {}).map { |job, body| [file, job, (body || {})['steps'] || []] }
    end
  end

  # The faults one workflow leaves, each prefixed by the file and job whose step it is, so a fault points at the job to
  # open rather than at the directory to search.
  def faults(carried)
    jobs(carried).flat_map do |file, job, steps|
      steps.grep(Hash).select { |step| suite_step?(step) && elsewhere?(step) && !states_list?(step) }
           .map { "#{file}:#{job} #{NO_LIST}" }
    end
  end

  # The list a run prints when it is asked for it, and the count alone when it is not. A spec of its own, in a directory
  # of its own, run through the same `.rspec` a contributor and every cell read: the formatter is what is under test, so
  # the child has to be started the way a job starts one. Both sides state the variable, the quiet side by unsetting it,
  # because a job that sets it would otherwise decide the answer for the child and this example would pass or fail with
  # the step that ran it rather than with the formatter: the Alpine cell caught exactly that when this file first ran
  # there, reddening the quiet side on a host whose step asks for the list.
  it 'names each example that skipped and its reason when the step asks, and prints the count alone when it does not' do
    Dir.mktmpdir('system-pending') do |temporary|
      spec = Pathname.new(temporary).join('skips_spec.rb')
      File.write(spec, <<~RUBY)
        RSpec.describe 'a host that states nothing' do
          it 'compares a fact this host does not state' do
            skip 'this host states no such fact'

            expect(1).to eq(2)
          end
        end
      RUBY

      asked = run_spec(spec, 'SPEC_PENDING_LIST' => '1')
      quiet = run_spec(spec, 'SPEC_PENDING_LIST' => nil)

      expect(asked).to include('this host states no such fact')
      expect(asked).to include('skips_spec.rb:2')
      expect(quiet).not_to include('this host states no such fact')
      expect(quiet).to include('1 example, 0 failures, 1 pending')
    end
  end

  # The repository's own workflow directory, through the reader every rule over it shares.
  it 'states the list at every step that runs the suite in a container or a virtual machine' do
    expect(faults(Workflows.carried(root))).to be_empty
  end

  # The fault that happened: a container cell running the suite with the tiers stated and no list, beside one that
  # states the list in the command and one that states it in an `env:` block. Only the first is named.
  it 'names the container cell that states no list, and only that one' do
    planted = {
      'quiet.yml' => { 'jobs' => { 'image' => { 'steps' => [
        { 'run' => 'docker run --rm -e SPEC_TIERS=fast,slow ruby:3.4 rspec spec' }
      ] } } },
      'inline.yml' => { 'jobs' => { 'image' => { 'steps' => [
        { 'run' => 'docker run --rm -e SPEC_TIERS=fast,slow -e SPEC_PENDING_LIST=1 ruby:3.4 rspec spec' }
      ] } } },
      'told.yml' => { 'jobs' => { 'image' => { 'steps' => [
        { 'run' => 'rspec spec', 'env' => { 'SPEC_TIERS' => 'fast,slow', 'SPEC_PENDING_LIST' => '1' } }
      ] } } }
    }

    expect(faults(planted)).to eq(["quiet.yml:image #{NO_LIST}"])
  end

  # The virtual machine's shape: the script a `with:` hands the action states the variable in its own lines, and the
  # near miss is the same script without them.
  it 'reads the script a virtual-machine action is handed, and names the one that states no list' do
    told = { 'uses' => 'vmactions/freebsd-vm@v1',
             'with' => { 'run' => "SPEC_TIERS=fast,slow\nexport SPEC_TIERS\nSPEC_PENDING_LIST=1\n" \
                                  "export SPEC_PENDING_LIST\n$ruby /usr/local/bin/rspec spec" } }
    quiet = { 'uses' => 'vmactions/freebsd-vm@v1',
              'with' => { 'run' => "SPEC_TIERS=fast,slow\nexport SPEC_TIERS\n$ruby /usr/local/bin/rspec spec" } }

    expect(faults('vm.yml' => { 'jobs' => { 'bsd' => { 'steps' => [told] } } })).to be_empty
    expect(faults('vm.yml' => { 'jobs' => { 'bsd' => { 'steps' => [quiet] } } }))
      .to eq(["vm.yml:bsd #{NO_LIST}"])
  end

  # The steps this rule is not about: a runner's own host, a step naming one spec file, and one that runs a check
  # rather than the suite. Each states no list and must go unnamed.
  it 'leaves a runner host, a single spec file and a script alone' do
    steps = [{ 'run' => 'bundle exec rspec' },
             { 'run' => 'docker run --rm ruby:3.4 rspec spec/system/mruby_answers_spec.rb' },
             { 'run' => 'docker run --rm ruby:3.4 ruby script/size_check.rb' }]

    expect(faults('plain.yml' => { 'jobs' => { 'cell' => { 'steps' => steps } } })).to be_empty
  end

  # The child run, from the repository root so that the `.rspec` every job reads is the one it reads, with the suite's
  # own gem beside it rather than a dependency of its own.
  def run_spec(spec, environment)
    output, status = Open3.capture2e(environment, RbConfig.ruby, '-S', 'rspec', spec.to_s, :chdir => root.to_s)

    expect(status).to be_success, "the child rspec refused to run: #{output}"

    output
  end
end
