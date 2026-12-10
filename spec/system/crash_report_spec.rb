# frozen_string_literal: true

require 'spec_helper'
require 'pathname'
require 'yaml'

# A JVM that dies in native code fails no example. The process is gone, so there is no assertion to read, and the log
# tail names only the example that had started when it went: on 10 Dec `JRuby on Windows` died in `ntdll.dll` beside
# `environment_spec` and the re-run of the same tree passed, so nothing in the run said which frame it died in. What the
# JVM writes before it exits is the one record of that, and a job that keeps no such file leaves the crash to be
# inferred from whatever printed last.
RSpec.describe 'the report a JVM leaves when it dies' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # Read with aliases, so a workflow that states a job template once and refers to it is read rather than refused at.
  def ci
    @ci ||= YAML.safe_load(File.read(root.join('.github', 'workflows', 'ci.yml'), :encoding => Encoding::UTF_8),
                           :aliases => true)
  end

  # The two files a JVM writes when it dies: the report of the frames it was in, and the replay of the compilations
  # that led there, whose last entry is usually the one that crashed.
  def reports
    %w[hs_err_pid replay_pid]
  end

  # A job that runs a JVM, found by the setup step that names one rather than by the job's name: the macOS and Windows
  # jobs are the same interpreter on another host, so the line that says which is the line that decides this.
  def jvm_jobs(parsed)
    parsed.fetch('jobs').select do |_, job|
      job.fetch('steps', []).any? { |step| names_a_jvm?(step) }
    end
  end

  # The setup step that names the interpreter as `jruby`, which is the only step that says a job runs one.
  def names_a_jvm?(step)
    setting = step.is_a?(Hash) ? step['with'] : nil

    setting.is_a?(Hash) && setting['ruby-version'] == 'jruby'
  end

  # A step keeps the report when it collects both files and is asked to run after a step has already failed: a crash
  # fails the step it happened in, so a collector gated on the step before it passing is one a crash avoids.
  def keeps_report?(step)
    return false unless step['uses'].to_s.match?(%r{\Aactions/upload-artifact@})

    collected = step.fetch('with', {}).fetch('path', '').to_s

    reports.all? { |name| collected.include?(name) } && runs_after_a_failure?(step)
  end

  # `always()` is the one condition a crash cannot skip, and `failure()` and `cancelled()` are the two that name it.
  def runs_after_a_failure?(step)
    step['if'].to_s.match?(/always\(\)|failure\(\)|cancelled\(\)/)
  end

  # The jobs that run a JVM and keep no report, by the name a reader would open the job list to find.
  def unread(parsed)
    jvm_jobs(parsed).reject { |_, job| job.fetch('steps', []).any? { |step| keeps_report?(step) } }.keys
  end

  # A job set holding a job that runs a JVM, with the steps the example gives it.
  def planted(*steps)
    setup = { 'name' => 'Set up JRuby', 'uses' => 'ruby/setup-ruby@v1', 'with' => { 'ruby-version' => 'jruby' } }

    { 'jobs' => { 'windows' => { 'steps' => [setup, *steps] } } }
  end

  # A collector, as a workflow states one: the files it collects, and the condition it runs under.
  def collector(path, condition)
    { 'name' => 'Keep the report of a JVM that died', 'uses' => 'actions/upload-artifact@v4', 'if' => condition,
      'with' => { 'path' => path, 'if-no-files-found' => 'ignore' } }
  end

  it 'keeps the report of a JVM that died, on every job that runs one' do
    # A check that found no job at all has verified nothing, which is how a rewrite of the file would read as a pass.
    expect(jvm_jobs(ci)).not_to be_empty, 'no job in ci.yml names a JVM, so this read nothing'

    leaving = unread(ci)

    expect(leaving).to be_empty,
                       "#{leaving.join(', ')} run a JVM and keep no report of one that died, so a crash there is " \
                       'read from the last example that printed, not from the frames it died in'
  end

  it 'reads a job that keeps both files after a failure as one whose report a crash leaves a reader' do
    expect(unread(planted(collector("hs_err_pid*.log\nreplay_pid*.log", 'always()')))).to be_empty
  end

  # The fault a collector under the default condition has: it is skipped once the step it follows has failed, and a JVM
  # crash fails that step, so the one run that writes a report is the run that keeps none.
  it 'names a collector a crash would skip, since a crash fails the step it happened in' do
    expect(unread(planted(collector("hs_err_pid*.log\nreplay_pid*.log", 'success()')))).to eq(%w[windows])
  end

  # The frames say where it died and the replay says which compilation led there, and the second is what distinguishes a
  # defect in the compiler from one in the interpreter.
  it 'names a collector that keeps the frames and not the replay beside them' do
    expect(unread(planted(collector('hs_err_pid*.log', 'always()')))).to eq(%w[windows])
  end

  it 'names a job that runs a JVM and collects nothing at all' do
    expect(unread(planted)).to eq(%w[windows])
  end
end
