# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

# The badge answers a run's conclusion, and a job marked `continue-on-error: true` fails without changing it: a run of
# this project concluded `success` while its `JRuby on Windows` job had failed a new example, so a green badge was read
# as every job passing while one had not. The Status block names the jobs that may fail, which is what tells a reader
# what green means, and this holds that list to the workflow the badge links to, in both directions: a job exempted in
# the workflow and left out of the README, and a name in the README for a job that must pass, both fail here.
#
# The names are read from the sentence rather than from a list beside it, because the sentence is the only place a
# reader meets them. Everything between the phrase that opens it and the sentence that closes it is the list.
ALLOWED_FAILURES = /may fail without turning the badge red:(.*?)Every other job must pass\./m

RSpec.describe 'the jobs the README says may fail' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  def file(name)
    File.read(root.join(name), :encoding => Encoding::UTF_8)
  end

  # The jobs a workflow exempts, by the name its run reports them under: the name a reader matches in the job list, or
  # the job's key where it states none.
  def exempted_in(workflow)
    YAML.safe_load(workflow, :aliases => true).fetch('jobs').filter_map do |key, job|
      job.fetch('name', key) if job['continue-on-error']
    end
  end

  # The jobs the README's Status block names as allowed to fail.
  def named_in(readme)
    readme[ALLOWED_FAILURES, 1].to_s.scan(/`([^`]+)`/).flatten
  end

  # The names one side states and the other does not, in the words the fault is: the two directions are different
  # faults, so each one says which of them it is.
  def disagreement(named, exempted)
    (named - exempted).map { |name| "#{name} may fail in the README and must pass in the workflow" } +
      (exempted - named).map { |name| "#{name} may fail in the workflow and must pass in the README" }
  end

  it 'are the jobs ci.yml marks continue-on-error, and no other' do
    expect(disagreement(named_in(file('README.md')), exempted_in(file('.github/workflows/ci.yml')))).to be_empty
  end

  # The fault on the workflow's side alone: a job exempted there and unnamed in the README, which is the state this
  # project was in before the Status block said which jobs may fail. The fault is asked of the list rather than counted,
  # so a tree that has drifted says so in the example above rather than here as well.
  it 'fails when the workflow exempts a job the README does not name' do
    workflow = Plant.plant(file('.github/workflows/ci.yml'), "  head:\n",
                           "  nightly:\n    name: Ruby nightly\n    continue-on-error: true\n  head:\n")

    expect(disagreement(named_in(file('README.md')), exempted_in(workflow)))
      .to include('Ruby nightly may fail in the workflow and must pass in the README')
  end

  # The fault on the README's side alone: a name that sends a reader to a job which must pass, which is a reader told
  # that a failure is allowed where it is not.
  it 'fails when the README names a job the workflow does not exempt' do
    readme = Plant.plant(file('README.md'), '`JRuby on Windows`,', '`Ruby nightly` and `JRuby on Windows`,')

    expect(disagreement(named_in(readme), exempted_in(file('.github/workflows/ci.yml'))))
      .to include('Ruby nightly may fail in the README and must pass in the workflow')
  end
end
