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
RSpec.describe 'the allowed-failure report', :slow do
  around do |example|
    Dir.mktmpdir('allowed-failures') do |directory|
      @directory = Pathname.new(directory)
      example.run
    end
  end

  # The workflow names no file, so the run arrives on the standard input, and `-` is the name the script gives that
  # route. Both are read through one helper, so an example says which of the two it hands the report.
  def report(source: nil, stdin_data: nil)
    Open3.capture2e(RbConfig.ruby, script, *[source&.to_s].compact, :stdin_data => stdin_data)
  end

  def script
    Pathname.new(__dir__).join('..', '..', 'script', 'allowed_failures.rb').expand_path.to_s
  end

  # A run as the API answers one: its own conclusion, and the conclusion each of its jobs reached. A job the run has
  # not finished holds no conclusion at all, so an example says whether the job is still working with `statuses`.
  def run_file(conclusion:, jobs:, statuses: {})
    path = @directory.join('run.json')
    path.write(JSON.generate({ :conclusion => conclusion,
                               :jobs => jobs.map do |name, state|
                                 job = { :name => name, :conclusion => state }
                                 job[:status] = statuses.fetch(name) if statuses.key?(name)
                                 job
                               end }))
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

  it 'refuses a run that has not finished rather than calling the jobs still working failures' do
    path = run_file(:conclusion => '', :jobs => [['JRuby', ''], ['JRuby on Windows', '']],
                    :statuses => { 'JRuby' => 'in_progress', 'JRuby on Windows' => 'in_progress' })
    output, status = report(:source => path)

    expect(output).to include('waiting: JRuby on Windows has not finished, so this run answers nothing yet')
    expect(output).not_to include('red:')
    expect(output).not_to include('hidden:')
    expect(status.exitstatus).to eq(2)
  end

  # A run that is both red and unfinished: the verdict on the finished job is not this report's to give while another
  # job has answered nothing, and naming only the failure would read as a report about a run that had finished.
  it 'names only the job still working when a finished job beside it failed' do
    path = run_file(:conclusion => 'failure', :jobs => [['Ruby head', 'failure'], ['JRuby', '']],
                    :statuses => { 'Ruby head' => 'completed', 'JRuby' => 'in_progress' })
    output, status = report(:source => path)

    expect(output).to include('waiting: JRuby has not finished')
    expect(output).not_to include('red: Ruby head')
    expect(status.exitstatus).to eq(2)
  end

  it 'refuses a run that states no job rather than reading it as green' do
    path = run_file(:conclusion => 'success', :jobs => [])
    output, status = report(:source => path)

    expect(output).to include('refused: nothing to read: the run states no jobs')
    expect(status.exitstatus).to eq(2)
  end

  # The nightly job pipes the run in rather than naming a file, `gh run view <id> --json conclusion,jobs | ruby
  # script/allowed_failures.rb`, so the route the workflow takes is the one read here.
  it 'names the hidden job of a run piped in on the standard input' do
    output, status = report(:stdin_data => JSON.generate({ :conclusion => 'success',
                                                           :jobs => [{ :name => 'JRuby on Windows',
                                                                       :conclusion => 'failure' }] }))

    expect(output).to include('hidden: JRuby on Windows failed while the run concluded success')
    expect(status.exitstatus).to eq(1)
  end

  # The command line as a caller types it, which is the one route these examples read: the eight checks beside
  # this one state a banner and refuse a word they cannot read, and this script read its first word as a path,
  # so `--help` was answered with the errno a missing file is refused with.
  def command_line(*args, stdin_data: nil)
    Open3.capture2e(RbConfig.ruby, script, *args, :stdin_data => stdin_data)
  end

  it 'prints the usage it states and exits zero when asked for help, rather than naming a file of that name' do
    output, status = command_line('--help')

    expect(output).to include('usage: ruby script/allowed_failures.rb [FILE|-]')
    expect(output).not_to include('rb_sysopen')
    expect(status.exitstatus).to eq(0)
  end

  # `run.json red.json` answered about `run.json` and dropped the second, which is the fault that matters: the
  # dropped run is the one naming a job a green conclusion hid, so the caller was told every job of one run it
  # happened to name first did its work.
  it 'refuses a second run rather than reading the first and reporting it as green' do
    path = run_file(:conclusion => 'success', :jobs => [%w[Lint success]])
    other = @directory.join('red.json')
    other.write(JSON.generate({ :conclusion => 'success',
                                :jobs => [{ :name => 'JRuby on Windows', :conclusion => 'failure' }] }))
    output, status = command_line(path.to_s, other.to_s)

    expect(output).to include("allowed_failures: #{other} is not an argument (FILE or - for the standard input)")
    expect(output).not_to include('hidden')
    expect(status.exitstatus).to eq(2)
  end

  it 'refuses an option it does not read, naming it as an option rather than as a file' do
    output, status = command_line('--typo')

    expect(output).to include('allowed_failures: invalid option: --typo')
    expect(output).not_to include('rb_sysopen')
    expect(status.exitstatus).to eq(2)
  end

  # A `gh` that printed nothing leaves an empty standard input, and an empty one is the fault the file route states
  # rather than a run every job of which did its work.
  it 'refuses an empty standard input rather than reading it as green' do
    output, status = report(:stdin_data => '')

    expect(output).to include('refused: nothing to read: the run states no jobs')
    expect(status.exitstatus).to eq(2)
  end

  it 'reads a dash as the standard input it names' do
    output, status = report(:source => '-',
                            :stdin_data => JSON.generate({ :conclusion => 'success',
                                                           :jobs => [{ :name => 'Lint',
                                                                       :conclusion => 'success' }] }))

    expect(output).to be_empty
    expect(status.exitstatus).to eq(0)
  end

  # The fourth conclusion that means a job did its work, and the one no run of this project's own jobs has reached: a
  # job the API calls `neutral` answered nothing it was asked to fail at, so naming it would report a failure that did
  # not happen, and refusing the run would say the report could not read a run it read.
  it 'says nothing of a job the API calls neutral, which is neither a failure nor a fault' do
    path = run_file(:conclusion => 'success',
                    :jobs => [['Ruby 3.4 on ubuntu-latest', 'success'], ['A gated job', 'neutral']])
    output, status = report(:source => path)

    expect(output).to be_empty
    expect(status.exitstatus).to eq(0)
  end
end
