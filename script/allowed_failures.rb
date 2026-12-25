# frozen_string_literal: true

# Names every job that did not do its work in a run the badge calls green.
#
# A workflow may mark a job `continue-on-error: true`, and then that job can fail while the run concludes `success`. The
# conclusion is the one field a badge, a reader and a watch on the run all consult, so an allowed failure is invisible
# exactly where someone would act on it. Three jobs here are allowed to fail, and nothing in the badge says which: a run
# of this project concluded success while its `JRuby on Windows` job had failed a new example, and the failure was
# found only by opening the job list beside the conclusion.
#
# It reads the run's own answer, so the network is asked once and not by this script:
#
#   gh run view <id> --json conclusion,jobs | ruby script/allowed_failures.rb
#   ruby script/allowed_failures.rb run.json
#
# Silence and zero mean every job did its work. A job that did not is named, and the run is refused when its jobs
# cannot be read at all, because a check that read nothing has verified nothing. A run that has not finished is refused
# the same way, and for the same reason: a job still working holds no conclusion yet, so a report that read it as a
# failure would name a red main that never was one, which is the same defect as hiding a failure, from the other side.

require 'json'
require 'optparse'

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

  # Zero when every job is green, one when a job is not, and two when the run could not be read or has not finished.
  def run
    conclusion, jobs = read
    unfinished = jobs.reject { |job| finished?(job) }
    return waiting(unfinished) unless unfinished.empty?

    failed = failed_in(jobs)
    return 0 if failed.empty?

    failed.each { |job| puts line(job, conclusion) }
    1
  rescue JSON::ParserError, KeyError, SystemCallError, RuntimeError => e
    warn "refused: #{e.message}"
    2
  end

  private

  # The jobs that answered and did not do their work.
  def failed_in(jobs)
    jobs.reject { |job| GREEN.include?(job.fetch('conclusion').to_s) }
  end

  # A run with a job still working has no verdict to give, so it is refused the way a run that cannot be read is: the
  # jobs that have not answered are named and the report answers two. What it must not do is call such a job a failure,
  # which reports a red main that never was one.
  def waiting(jobs)
    jobs.each { |job| puts "waiting: #{job.fetch('name')} has not finished, so this run answers nothing yet" }
    2
  end

  # Whether a job has answered at all. The API states `status` beside `conclusion`, and a job still queued or working
  # carries neither a conclusion nor a verdict. An answer without the field is an older one, read as finished.
  def finished?(job)
    status = job['status']
    status.nil? || status == 'completed'
  end

  # The run's own conclusion and its jobs, from the JSON a run answers with. A run that states no job, or that names no
  # conclusion, is refused rather than read as green.
  def read
    text = piped? ? given : File.read(@source, :encoding => Encoding::UTF_8)
    raise NOTHING if text.strip.empty?

    document = JSON.parse(text)
    jobs = document['jobs']
    raise NOTHING unless jobs.is_a?(Array) && !jobs.empty?

    [document.fetch('conclusion').to_s, jobs]
  end

  def piped?
    @source.nil? || @source == '-'
  end

  # The run a caller piped in, read as UTF-8 whatever the caller's locale says: a job's name is the workflow's own
  # text, so a name with letters outside ASCII is a name like any other, and a bare C locale would read those bytes as
  # US-ASCII and refuse the run. The standard input takes `set_encoding` rather than a read option, and it is set before
  # the read so the bytes are tagged as they arrive.
  def given
    $stdin.set_encoding(Encoding::UTF_8)
    $stdin.read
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

# The one word this check reads is a path of run output, and `-` names the standard input. It read no command
# line before, so `--help` was taken for a path and answered with the errno a missing file is refused with, and a
# second word was dropped in silence: handed two runs, it answered about the first and said every job of it did its
# work. It states a banner and refuses what it cannot read, as the eight checks beside it do, and a word after the
# path is sized the same as an option, because either one asks a question this check will not answer.
if $PROGRAM_NAME == __FILE__
  begin
    OptionParser.new do |parser|
      parser.banner = 'usage: ruby script/allowed_failures.rb [FILE|-]'
    end.parse!
  rescue OptionParser::ParseError => e
    warn "allowed_failures: #{e.message} (FILE or - for the standard input)"
    exit 2
  end

  unless ARGV.size <= 1
    warn "allowed_failures: #{ARGV[1]} is not an argument (FILE or - for the standard input)"
    exit 2
  end

  exit AllowedFailures.new(ARGV.first).run
end
