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

  # Every workflow this repository carries, by file name: a job that runs a JVM is a job wherever it is filed, and
  # `hidden.yml` beside `ci.yml` is exactly where such a job moved to once already.
  def workflows
    @workflows ||= root.join('.github', 'workflows').glob('*.yml').sort.to_h do |path|
      [path.basename.to_s, YAML.safe_load(File.read(path, :encoding => Encoding::UTF_8), :aliases => true)]
    end
  end

  # Every job of every workflow, under the file and key a reader would look it up by, so a failure can say where.
  def jobs(parsed = nil)
    (parsed || workflows).flat_map do |file, document|
      document.fetch('jobs', {}).map { |key, job| ["#{file}:#{key}", job] }
    end.to_h
  end

  # A job that runs a JVM, found by the setup step that names one rather than by the job's name: the macOS and Windows
  # jobs are the same interpreter on another host, and a rename of the key is not what decides this.
  def jvm_jobs(parsed = nil)
    jobs(parsed).select { |_, job| job.fetch('steps', []).any? { |step| names_a_jvm?(step) } }
  end

  def names_a_jvm?(step)
    setting = step.is_a?(Hash) ? step['with'] : nil

    setting.is_a?(Hash) && setting['ruby-version'].to_s.match?(/jruby/i)
  end

  # The two files a JVM writes when it dies: the report of the frames it was in, and the replay of the compilations
  # that led there, whose last entry is usually the one that crashed.
  def reports
    %w[hs_err_pid replay_pid]
  end

  # A job keeps the report when a step after the one that runs the suite collects both files under a condition a crash
  # cannot skip: a collector before that step, or one gated on it having passed, keeps nothing the run that needs it.
  def keeps_report?(job)
    steps = job.fetch('steps', [])
    suite = steps.index { |step| step.is_a?(Hash) && step['run'].to_s.match?(/\brspec\b/) }
    return false if suite.nil?

    steps.each_with_index.any? { |step, at| at > suite && keeps_report_at?(step) }
  end

  def keeps_report_at?(step)
    return false unless step.is_a?(Hash) && keeps_a_report?(step['uses'])

    collected = collected_lines(step)

    reports.all? { |name| collected.any? { |line| line.match?(/\A.*#{name}\*\.log\z/) } } && runs_after_a_failure?(step)
  end

  # The files a collector names, as a workflow writes them: one path, which may be a block of them or a comma list.
  def collected_lines(step)
    step.fetch('with', {})['path'].to_s.split(/[\n,]/).map(&:strip)
  end

  # `upload-artifact@v4` and later, since the third could not be asked to write to a run and is retired: a collector on
  # a version that no longer runs keeps nothing while reading as one that does.
  def keeps_a_report?(action)
    version = action.to_s[%r{\Aactions/upload-artifact@v(\d+)\z}, 1]

    !version.nil? && version.to_i >= 4
  end

  # `always()` and `failure()` run a step the suite has already failed, and so does a condition that negates
  # `cancelled()`. A bare `cancelled()` does not: it is false when a step failed, which is what a crash is.
  def runs_after_a_failure?(step)
    step['if'].to_s.match?(/always\(\)|failure\(\)|!\s*cancelled\(\)/)
  end

  # The jobs that run a JVM and keep no report, by the name the job list shows, so a reader can find the one to fix.
  def unread(parsed = nil)
    jvm_jobs(parsed).reject { |_, job| keeps_report?(job) }.map { |key, job| job['name'] || key }
  end

  # A JVM writes its report beside its working directory, and into the temporary directory when that one cannot be
  # written. A collector that reaches only the first keeps nothing on the run that falls back, which is the run the
  # collector exists for.
  def collects_a_fallback?(job)
    job.fetch('steps', []).any? do |step|
      next false unless step.is_a?(Hash) && keeps_a_report?(step['uses'])

      lines = collected_lines(step)

      reports.all? { |name| lines.any? { |line| line.match?(%r{\A\$\{\{\s*runner\.temp\s*\}\}/#{name}\*\.log\z}) } }
    end
  end

  # The jobs that reach the working directory and not the temporary one.
  def unread_from_temp(parsed = nil)
    jvm_jobs(parsed).reject { |_, job| collects_a_fallback?(job) }.map { |key, job| job['name'] || key }
  end

  # A job set holding one job that runs a JVM and the suite beside it, with the steps the example adds to those.
  def planted(*steps)
    setup = { 'name' => 'Set up JRuby', 'uses' => 'ruby/setup-ruby@v1', 'with' => { 'ruby-version' => 'jruby' } }
    suite = { 'name' => 'Test', 'run' => 'rspec spec' }

    { 'planted.yml' => { 'jobs' => { 'windows' => { 'name' => 'Windows', 'steps' => [setup, suite, *steps] } } } }
  end

  # A collector, as a workflow states one: the files it collects, and the condition it runs under.
  def collector(path, condition, version = 'v4')
    { 'name' => 'Keep the report of a JVM that died', 'uses' => "actions/upload-artifact@#{version}", 'if' => condition,
      'with' => { 'path' => path, 'if-no-files-found' => 'ignore' } }
  end

  def both_files
    "hs_err_pid*.log\nreplay_pid*.log"
  end

  it 'keeps the report of a JVM that died, on every job that runs one' do
    # A check that found no job at all has verified nothing, which is how a rewrite of the file would read as a pass.
    expect(jvm_jobs).not_to be_empty, 'no job in a workflow names a JVM, so this read nothing'

    leaving = unread

    expect(leaving).to be_empty,
                       "these jobs run a JVM and keep no report of one that died: #{leaving.join(', ')}"
  end

  it 'reads a collector after the suite that keeps both files as one a crash leaves a reader' do
    expect(unread(planted(collector(both_files, 'always()')))).to be_empty
  end

  it 'collects the report from the temporary directory as well as the one it works in' do
    leaving = unread_from_temp

    expect(leaving).to be_empty,
                       'these jobs keep a crash report from the workspace only, and a JVM that cannot write there ' \
                       "writes to the temporary directory: #{leaving.join(', ')}"
  end

  # The fault of a collector that reads the workspace alone: the one case where the JVM writes its report somewhere
  # else is the case where a run keeps nothing.
  it 'names a collector that reaches the workspace and not the temporary directory' do
    expect(unread_from_temp(planted(collector(both_files, 'always()')))).to eq(%w[Windows])
  end

  # And the good case the example above is measured against, so a check that answered the same way twice would fail.
  it 'reads a collector that reaches both directories as one a report cannot escape' do
    both_places = "hs_err_pid*.log\nreplay_pid*.log\n${{ runner.temp }}/hs_err_pid*.log\n" \
                  '${{ runner.temp }}/replay_pid*.log'

    expect(unread_from_temp(planted(collector(both_places, 'always()')))).to be_empty
  end

  it 'reads a condition that negates cancelled as one that runs after a failure' do
    expect(unread(planted(collector(both_files, '!cancelled()')))).to be_empty
  end

  # The fault a collector under the default condition has: it is skipped once the step it follows has failed, and a JVM
  # crash fails that step, so the one run that writes a report is the run that keeps none.
  it 'names a collector a crash would skip, since a crash fails the step it happened in' do
    expect(unread(planted(collector(both_files, 'success()')))).to eq(%w[Windows])
  end

  # `cancelled()` is false when a step failed, so a collector gated on it alone is skipped by every crash and kept for
  # the one thing that writes no report.
  it 'names a collector gated on a cancelled run alone, which a crash is not' do
    expect(unread(planted(collector(both_files, 'cancelled()')))).to eq(%w[Windows])
  end

  # A collector placed before the suite runs while there is nothing to collect, which is the placement that reads as the
  # step being there.
  it 'names a collector placed before the step that runs the suite' do
    early = { 'planted.yml' => { 'jobs' => { 'windows' => { 'name' => 'Windows', 'steps' => [
      { 'name' => 'Set up JRuby', 'uses' => 'ruby/setup-ruby@v1', 'with' => { 'ruby-version' => 'jruby' } },
      collector(both_files, 'always()'), { 'name' => 'Test', 'run' => 'rspec spec' }
    ] } } } }

    expect(unread(early)).to eq(%w[Windows])
  end

  # The frames say where it died and the replay says which compilation led there, and the second is what distinguishes a
  # defect in the compiler from one in the interpreter.
  it 'names a collector that keeps the frames and not the replay beside them' do
    expect(unread(planted(collector('hs_err_pid*.log', 'always()')))).to eq(%w[Windows])
  end

  it 'names a collector on a version of the action that no longer runs' do
    expect(unread(planted(collector(both_files, 'always()', 'v3')))).to eq(%w[Windows])
  end

  it 'names a job that runs a JVM and collects nothing at all' do
    expect(unread(planted)).to eq(%w[Windows])
  end
end
