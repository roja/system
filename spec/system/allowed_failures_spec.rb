# frozen_string_literal: true

require 'spec_helper'
require 'json'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# The conclusion of a run is the field a badge and a reader trust, and two jobs here may fail without moving it. These
# examples hand the report the shape of the failure that was found by hand on 8 Dec, a run whose conclusion read success
# while `JRuby on Windows` had failed a new example; a run with nothing wrong with it, which must say nothing at all; a
# red run, which must not be described as hidden; and a run that states no job, which is a fault in how it was asked
# rather than a pass.
RSpec.describe 'the allowed-failure report' do
  around do |example|
    Dir.mktmpdir('allowed-failures') do |directory|
      @directory = Pathname.new(directory)
      example.run
    end
  end

  def report(source:)
    Open3.capture2e(RbConfig.ruby, script, source.to_s)
  end

  def script
    Pathname.new(__dir__).join('..', '..', 'script', 'allowed_failures.rb').expand_path.to_s
  end

  # A run as the API answers one: its own conclusion, and the conclusion each of its jobs reached.
  def run_file(conclusion:, jobs:)
    path = @directory.join('run.json')
    path.write(JSON.generate({ :conclusion => conclusion,
                               :jobs => jobs.map { |name, state| { :name => name, :conclusion => state } } }))
    path
  end

  it 'names the jobs a green conclusion hid, including one that was stopped rather than failed' do
    path = run_file(:conclusion => 'success',
                    :jobs => [['Ruby 3.4 on ubuntu-latest', 'success'],
                              ['JRuby on Windows', 'failure'],
                              ['A container with a memory limit', 'cancelled']])
    output, status = report(:source => path)

    expect(output).to include('hidden: JRuby on Windows failed while the run concluded success')
    expect(output).to include('hidden: A container with a memory limit failed')
    expect(output).not_to include('Ruby 3.4 on ubuntu-latest')
    expect(status.exitstatus).to eq(1)
  end

  it 'says nothing and passes when every job did its work' do
    path = run_file(:conclusion => 'success',
                    :jobs => [['Ruby 3.4 on ubuntu-latest', 'success'], ['Lint', 'success'], ['Ruby head', 'skipped']])
    output, status = report(:source => path)

    expect(output).to be_empty
    expect(status.exitstatus).to eq(0)
  end

  it 'names a job in a red run without calling it hidden, since the conclusion already said so' do
    path = run_file(:conclusion => 'failure', :jobs => [['Ruby head', 'failure']])
    output, status = report(:source => path)

    expect(output).to include('red: Ruby head failed, and the run concluded failure')
    expect(output).not_to include('hidden')
    expect(status.exitstatus).to eq(1)
  end

  it 'refuses a run that states no job rather than reading it as green' do
    path = run_file(:conclusion => 'success', :jobs => [])
    output, status = report(:source => path)

    expect(output).to include('refused: nothing to read: the run states no jobs')
    expect(status.exitstatus).to eq(2)
  end
end
