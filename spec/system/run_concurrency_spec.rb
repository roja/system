# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

# A push creates a run, and without a `concurrency` group GitHub keeps every run it creates: in one session three
# pushes to one branch left the superseded runs queued, each had to be cancelled by hand, and a reader matching a check
# to a commit had two runs of the same pull request to choose from.
#
# The group is only half of it, because a run of this workflow is two different things. A push to a pull request makes
# a run that the next push turns into a duplicate, so the newcomer must end it. A push to `main` and the weekly run make
# runs that are records rather than duplicates: `hidden.yml` is triggered by a finished run of `main`, and the weekly
# run is the evidence the support claim rests on, so ending either deletes evidence instead of tidying a queue. This
# holds the block to both, by resolving it for each of those events rather than by reading the text of it, so a rule
# that cancels a record fails here as well as one that cancels nothing.
#
# The rule is read from every workflow that answers a pull request, rather than from `ci.yml` by name, because a second
# one exists: `timings.yml` runs on a pull request that touches its instrument, so a push to that pull request leaves a
# superseded census running for a commit nobody will read. A workflow that answers only the records states no block, and
# `hidden.yml` must not, since each of its runs reads a different finished run of `CI`.
#
# Each event below carries the values GitHub answers inside the expression, so the block is resolved the way the runner
# resolves it. Two pushes to one pull request differ only in the commit, which is what shows a group keyed on the commit
# rather than on the pull request.

# A push to a pull request, and the push that supersedes it: the same pull request, a different commit.
PULL_REQUEST = { :name => 'pull_request', :pull_request => 216, :ref => 'refs/pull/216/merge',
                 :sha => 'a' * 40 }.freeze
SUPERSEDED_PUSH = PULL_REQUEST.merge(:sha => 'b' * 40).freeze

# The two runs that are evidence rather than duplicates, and so must be left to finish.
PUSH_TO_MAIN = { :name => 'push', :pull_request => nil, :ref => 'refs/heads/master',
                 :sha => 'c' * 40 }.freeze
WEEKLY_RUN = { :name => 'schedule', :pull_request => nil, :ref => 'refs/heads/master',
               :sha => 'c' * 40 }.freeze
RECORDS = [PUSH_TO_MAIN, WEEKLY_RUN].freeze

# The fault the missing block leaves, named once because the example that plants it quotes it back.
NO_BLOCK = 'states no concurrency block, so a run a push superseded is queued beside its successor ' \
           'rather than ended'

RSpec.describe 'the concurrency group every run of CI joins' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # Every workflow this repository carries, by file name, parsed, so the rule is asked of each rather than of one file
  # by name: a workflow added later is read without this file being edited again.
  def workflows
    @workflows ||= root.join('.github', 'workflows').glob('*.yml').sort.to_h do |path|
      [path.basename.to_s, YAML.safe_load(File.read(path, :encoding => Encoding::UTF_8), :aliases => true)]
    end
  end

  # The events a workflow answers. `on` is one of the words a YAML parser reads as a boolean, so the key arrives as
  # `true`, and a planted example may hand it over as the string: both are read, since the file's own key is the first.
  def triggers(parsed)
    stated = parsed['on'] || parsed[true]
    case stated
    when String then [stated]
    when Array then stated
    when Hash then stated.keys
    else []
    end
  end

  # Whether a workflow's runs are duplicated by a push to a pull request, which is the only case this rule ends.
  def answers_pull_request?(parsed)
    triggers(parsed).include?('pull_request')
  end

  # What GitHub answers for one name inside an expression, as the value the expression compares or joins.
  def answer(name, event)
    case name
    when /\A'(.*)'\z/, /\A"(.*)"\z/ then Regexp.last_match(1)
    when 'true' then true
    when 'false' then false
    when 'github.workflow' then 'CI'
    when 'github.event_name' then event.fetch(:name)
    when 'github.event.pull_request.number' then event.fetch(:pull_request)
    when 'github.ref' then event.fetch(:ref)
    when 'github.sha' then event.fetch(:sha)
    else raise "this check cannot read #{name.inspect}, so it cannot vouch for the block that states it"
    end
  end

  # `a || b`: the first of the alternatives that answers something rather than nothing, which is what makes the group
  # fall back to the ref on a push to `main`, where there is no pull request number.
  def either(expression, event)
    expression.split('||').map { |name| answer(name.strip, event) }.find { |value| value && value != '' }
  end

  # `a == b` and `a != b`, which is the whole of what a cancellation is stated as here.
  def holds?(condition, event)
    left, operator, right = condition.partition(/==|!=/)
    raise "this check cannot read #{condition.inspect} as a condition" if operator.empty?

    same = answer(left.strip, event) == answer(right.strip, event)
    operator == '!=' ? !same : same
  end

  # The group a run of this event joins, or nil when the block states none. Built from the block's own expression, with
  # every `${{ }}` answered for the event, so two events share a group only if GitHub would put them in one.
  def group_of(carried, event)
    stated = (carried || {})['group']
    return nil if stated.nil?

    filled = stated.to_s.gsub(/\$\{\{\s*(.*?)\s*\}\}/m) { either(Regexp.last_match(1), event).to_s }
    filled.empty? ? nil : filled
  end

  # Whether a run of this event ends the runs already going in its group. A block that states nothing cancels nothing,
  # which is GitHub's own default, and a stated condition is resolved for the event rather than taken as written.
  def cancels?(carried, event)
    stated = (carried || {})['cancel-in-progress']
    return false if stated.nil?
    return stated if [true, false].include?(stated)

    condition = stated.to_s[/\A\$\{\{\s*(.*?)\s*\}\}\z/m, 1]
    raise "this check cannot read #{stated.inspect} as a cancellation" if condition.nil?

    holds?(condition, event)
  end

  # The faults one pull request's runs leave: no group at all, a group that moves between two pushes to the same pull
  # request, and a block that states no cancellation for it. The group is passed in so the record below is read against
  # the same one.
  def pull_request_faults(carried, group)
    faults = []
    faults << 'resolves no group for a pull request, so every run of one queues' if group.nil?
    if group != group_of(carried, SUPERSEDED_PUSH)
      faults << 'resolves a different group for the push that supersedes one, so the superseded run is kept'
    end
    faults << 'does not cancel the run a push to a pull request superseded' unless cancels?(carried, PULL_REQUEST)

    faults
  end

  # The faults one record's runs leave: a cancellation stated for it, which ends the run `hidden.yml` reads, and a group
  # it shares with a pull request that cancels, which ends it without a word in the block about the record at all.
  def record_faults(carried, record, group)
    faults = []
    if cancels?(carried, record)
      faults << "cancels the #{record.fetch(:name)} run of main, which `hidden.yml` reads as evidence"
    end
    if group && cancels?(carried, PULL_REQUEST) && group_of(carried, record) == group
      faults << "gives a pull request and the #{record.fetch(:name)} run of main one group, so that run ends instead"
    end

    faults
  end

  # The faults, one line each, in the order they would be read. Handed the block it reads, so an example can plant the
  # fault the check is meant to catch and the real file is read through the same method.
  def concurrency_faults(carried)
    return [NO_BLOCK] if carried.nil?

    group = group_of(carried, PULL_REQUEST)
    pull_request_faults(carried, group) + RECORDS.flat_map { |record| record_faults(carried, record, group) }
  end

  # The faults the workflows that answer a pull request leave, each line prefixed by the file it belongs to: one file
  # per reading, since a fault that named no file would leave a reader to open them all.
  def workflow_faults(carried)
    carried.flat_map do |name, parsed|
      next [] unless answers_pull_request?(parsed)

      concurrency_faults(parsed['concurrency']).map { |fault| "#{name} #{fault}" }
    end
  end

  # The group holds a superseded run of a pull request through to the end, and the false is stated by the block rather
  # than left to GitHub's default: a stated rule is one this check reads, and a default is one nobody can see.
  it 'ends the run a push to a pull request superseded, in every workflow that answers one' do
    expect(workflows.keys.select { |name| answers_pull_request?(workflows[name]) }).to include('ci.yml', 'timings.yml')
    expect(workflow_faults(workflows)).to be_empty
  end

  # The fault that happened here: no concurrency block at all, three runs of one branch kept and cancelled by hand.
  it 'names a workflow that states no concurrency block' do
    expect(concurrency_faults(nil)).to eq([NO_BLOCK])
  end

  # The same fault in a file the check did not used to read, and the reason it reads every workflow now: a workflow that
  # answers a pull request and states no block, beside one that answers the clock and correctly states none.
  it 'names the workflow that answers a pull request with no block, and only that one' do
    planted = { 'aimed.yml' => { 'on' => { 'pull_request' => nil } },
                'clock.yml' => { 'on' => { 'schedule' => [{ 'cron' => '0 16 * * 2' }] } } }

    expect(workflow_faults(planted)).to eq(["aimed.yml #{NO_BLOCK}"])
  end

  # A group keyed on the commit dates a run to it, so the push that supersedes one joins a group of its own and the
  # superseded run is kept: the queue this rule exists to end.
  it 'names a group keyed on the commit rather than the pull request' do
    planted = { 'group' => '${{ github.workflow }}-${{ github.sha }}',
                'cancel-in-progress' => '${{ github.event_name == \'pull_request\' }}' }

    expect(concurrency_faults(planted)).to eq(
      ['resolves a different group for the push that supersedes one, so the superseded run is kept']
    )
  end

  # The rule stated for every event, which is the tidy queue that deletes the two pieces of evidence this repository
  # reads: the finished run of `main` and the weekly one.
  it 'names a cancellation stated for every event, records included' do
    planted = { 'group' => '${{ github.workflow }}-${{ github.event.pull_request.number || github.ref }}',
                'cancel-in-progress' => true }

    expect(concurrency_faults(planted)).to eq(
      ['cancels the push run of main, which `hidden.yml` reads as evidence',
       'cancels the schedule run of main, which `hidden.yml` reads as evidence']
    )
  end

  # The near miss, and the reason the cancellation is stated for a pull request rather than for everything but the
  # clock: a push to `main` would still end the run `hidden.yml` reads.
  it 'names a cancellation stated for every event but the clock' do
    planted = { 'group' => '${{ github.workflow }}-${{ github.event.pull_request.number || github.ref }}',
                'cancel-in-progress' => '${{ github.event_name != \'schedule\' }}' }

    expect(concurrency_faults(planted)).to eq(
      ['cancels the push run of main, which `hidden.yml` reads as evidence']
    )
  end

  # One group for the whole workflow, which a pull request shares with the run of `main`, so the pull request's own
  # cancellation ends a run it has nothing to do with. The two faults are the push and the weekly run that group
  # collects, both of which its cancellation would end.
  it 'names one group for a pull request and for the runs of main' do
    planted = { 'group' => '${{ github.workflow }}',
                'cancel-in-progress' => '${{ github.event_name == \'pull_request\' }}' }

    expect(concurrency_faults(planted)).to eq(
      ['gives a pull request and the push run of main one group, so that run ends instead',
       'gives a pull request and the schedule run of main one group, so that run ends instead']
    )
  end

  # A rule that cancels nothing leaves the run a push superseded queued beside its successor, which is the same queue
  # the missing block leaves and a quieter way of stating it.
  it 'names a block that states no cancellation at all' do
    planted = { 'group' => '${{ github.workflow }}-${{ github.event.pull_request.number || github.ref }}' }

    expect(concurrency_faults(planted)).to eq(
      ['does not cancel the run a push to a pull request superseded']
    )
  end
end
