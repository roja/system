# frozen_string_literal: true

# Names every job that did not do its work in a run the badge calls green.
#
# A workflow may mark a job `continue-on-error: true`, and then that job can fail while the run concludes `success`. The
# conclusion is the one field a badge, a reader and a watch on the run all consult, so an allowed failure is invisible
# exactly where someone would act on it. Two jobs here are allowed to fail, and nothing in the badge says which: a run
# of this project concluded success while its `JRuby on Windows` job had failed a new example, and the failure was
# found only by opening the job list beside the conclusion.
#
# It reads the run's own answer, so the network is asked once and not by this script:
#
#   gh run view <id> --json conclusion,jobs | ruby script/allowed_failures.rb
#   ruby script/allowed_failures.rb run.json
#
# Silence and zero mean every job did its work. A job that did not is named, and the run is refused when its jobs
# cannot be read at all, because a check that read nothing has verified nothing.

require 'json'

# The jobs of one run that are not green, and whether the run's own conclusion hid them.
class AllowedFailures
  # The conclusions that mean a job did its work. Every other one means it did not: `cancelled` and `timed_out` are
  # here because a job that was stopped or that ran out of time answered nothing either.
  GREEN = %w[success skipped neutral].freeze

  # The message for a run that holds no job to read, which is a fault in how the run was asked rather than a pass.
  NOTHING = 'nothing to read: the run states no jobs'

  # Where the run is read from: a file, or the standard input when the caller pipes one in.
  def initialize(source)
    @source = source
  end

  # Zero when every job is green, one when a job is not, and two when the run could not be read.
  def run
    conclusion, jobs = read
    failed = jobs.reject { |job| GREEN.include?(job.fetch('conclusion').to_s) }
    return 0 if failed.empty?

    failed.each { |job| puts line(job, conclusion) }
    1
  rescue JSON::ParserError, KeyError, SystemCallError, RuntimeError => e
    warn "refused: #{e.message}"
    2
  end

  private

  # The run's own conclusion and its jobs, from the JSON a run answers with. A run that states no job, or that names no
  # conclusion, is refused rather than read as green.
  def read
    text = piped? ? $stdin.read : File.read(@source)
    raise NOTHING if text.strip.empty?

    document = JSON.parse(text)
    jobs = document['jobs']
    raise NOTHING unless jobs.is_a?(Array) && !jobs.empty?

    [document.fetch('conclusion').to_s, jobs]
  end

  def piped?
    @source.nil? || @source == '-'
  end

  # One line per job, saying which of the two things happened: the run hid the failure, or the run was red already.
  def line(job, conclusion)
    name = job.fetch('name')
    if conclusion == 'success'
      "hidden: #{name} failed while the run concluded success"
    else
      "red: #{name} failed, and the run concluded #{conclusion}"
    end
  end
end

exit AllowedFailures.new(ARGV.first).run if $PROGRAM_NAME == __FILE__
