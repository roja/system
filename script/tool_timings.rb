# frozen_string_literal: true

# Times the calls that start a platform tool, one fresh interpreter to a reading, and prints every reading beside the
# median, the ninetieth percentile and how many overran a deadline.
#
# On Windows each of these calls starts PowerShell, and the first call in a process pays that start: `Uptime.seconds`
# reads the boot moment once and keeps it. The deadline such a call runs under exists to bound a wedged tool, so the
# number worth knowing is the tail of that start rather than its middle, which is why every reading is its own
# interpreter. A call that answers nil is counted beside its reading: a fast nil is a different fault from a slow one,
# and a reading with no answer behind it is not evidence about the deadline.
#
#   ruby script/tool_timings.rb                 # twelve readings of each call
#   ruby script/tool_timings.rb --samples 30
#   ruby script/tool_timings.rb --call uptime --json
#
# A reading is the child's own measurement from the moment before its call to the moment after, so the interpreter it
# runs in is not part of it. `spec/system/tool_timings_spec.rb` is the known-fault test: it feeds the summary a reading
# past each deadline and a reading whose answer is nil, and checks each comes back counted.

require 'json'
require 'open3'
require 'optparse'
require 'pathname'
require 'rbconfig'

# The readings, and what they say once they are put together.
module ToolTimings
  # Each call this times: the name a caller passes, and the expression a child runs.
  CALLS = {
    'uptime' => 'System::Uptime.seconds',
    'volumes' => 'System::Filesystem.mounts'
  }.freeze

  # The deadlines the timed calls sit under, in seconds: the one a cheap source gets, and the one a call that starts an
  # interpreter is given.
  DEADLINES = [10, 30].freeze

  # The library a reading loads, which is the one beside this script.
  LIB = Pathname.new(__dir__).join('..', 'lib').expand_path.to_s

  module_function

  # One reading, in milliseconds, with the answer it was taken against: a child measures its own call, so nothing this
  # process does is inside the number.
  def reading(expression)
    code = <<~RUBY
      require 'system'
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      answer = (#{expression})
      elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
      print elapsed.round(1)
      warn answer.inspect
    RUBY
    output, error, status = Open3.capture3(RbConfig.ruby, '-I', LIB, '-e', code)
    raise "a reading failed: #{error}" unless status.success?

    [output.to_f, error.strip]
  end

  # The readings as the numbers a decision needs: the middle, the tail, the count past each deadline, and the count that
  # came back with no answer.
  def summary(readings, answers, deadlines: DEADLINES)
    ordered = readings.sort
    {
      'readings' => readings,
      'median' => percentile(ordered, 50),
      'p90' => percentile(ordered, 90),
      'max' => ordered.last,
      'over' => deadlines.to_h { |seconds| [seconds, readings.count { |ms| ms > seconds * 1000 }] },
      'no_answer' => answers.count('nil')
    }
  end

  # The reading at a percentile, nearest rank, which repeats a reading rather than inventing one between two.
  def percentile(ordered, percent)
    return nil if ordered.empty?

    ordered[[(percent / 100.0 * ordered.length).ceil - 1, 0].max]
  end
end

if $PROGRAM_NAME == __FILE__
  options = { :samples => 12, :calls => ToolTimings::CALLS.keys, :json => false }

  begin
    OptionParser.new do |parser|
      parser.banner = 'usage: ruby script/tool_timings.rb [--samples N] [--call NAME] [--json]'
      parser.on('--samples N', Integer, 'readings of each call, which defaults to twelve') do |count|
        options[:samples] = count
      end
      parser.on('--call NAME', 'the call to time, which defaults to every one named') do |name|
        abort "no call named #{name}: the ones this times are #{ToolTimings::CALLS.keys.join(', ')}" unless
          ToolTimings::CALLS.key?(name)

        options[:calls] = [name]
      end
      parser.on('--json', 'print one object rather than a line for each reading') { options[:json] = true }
    end.parse!
  rescue OptionParser::ParseError => e
    warn "tool_timings: #{e.message} (--samples N, --call NAME, --json)"
    exit 2
  end

  # An argument left in `ARGV` was dropped, and the whole census ran and exited 0, which reads as the readings having
  # been taken: the count this refuses to print is not the only way a census can answer a question nobody asked.
  unless ARGV.empty?
    warn "tool_timings: #{ARGV.first} is not an option (--samples N, --call NAME, --json)"
    exit 2
  end

  # A census of no readings answers a median of nothing, and the line around it still reads as a census of the calls it
  # names, so a count the readings cannot be taken from is refused rather than printed. The count arrives as free text
  # from a dispatch form, which is where a zero comes from.
  if options[:samples] < 1
    warn 'tool_timings: --samples takes a count of one or more (--samples N, --call NAME, --json)'
    exit 2
  end

  censuses = options[:calls].to_h do |name|
    readings = []
    answers = []
    options[:samples].times do
      milliseconds, answer = ToolTimings.reading(ToolTimings::CALLS[name])
      readings << milliseconds
      answers << answer
    end
    [name, ToolTimings.summary(readings, answers)]
  end

  if options[:json]
    puts JSON.generate(censuses)
  else
    censuses.each do |name, census|
      over = ToolTimings::DEADLINES.map { |seconds| "#{census['over'][seconds]} over #{seconds} s" }.join(', ')
      puts "#{name}: #{census['readings'].length} readings, median #{census['median']} ms, " \
           "p90 #{census['p90']} ms, max #{census['max']} ms, #{over}, #{census['no_answer']} with no answer"
      puts "  readings: #{census['readings'].join(' ')}"
    end
  end
end
