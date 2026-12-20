# frozen_string_literal: true

require 'spec_helper'
require 'open3'

require_relative '../../script/tool_timings'

# A census is worth what it counts. These examples feed the summary the readings a deadline decision turns on: one past
# the deadline a cheap source gets, one past the deadline the calls that start an interpreter are given, and one that
# came back with no answer at all, which is the shape a call that timed out has. The last example takes a reading of a
# sleep whose length it knows, which is what says the number is the call's own rather than the interpreter's.
#
# The count of readings arrives as free text from a dispatch form, so its edges are run as the command is run: a count
# the readings cannot be taken from used to print `0 readings, median  ms` and exit 0, which reads as a census.
RSpec.describe 'the tool timings census', :slow do
  def census(*arguments)
    script = Pathname.new(__dir__).join('..', '..', 'script', 'tool_timings.rb').expand_path

    Open3.capture2e(RbConfig.ruby, script.to_s, *arguments)
  end

  it 'counts a reading past each deadline, and the ones that came back with no answer' do
    census = ToolTimings.summary([1_310.0, 4_900.0, 11_000.0, 31_000.0], %w[1234 nil 1234 nil])

    expect(census['over'][10]).to eq(2)
    expect(census['over'][30]).to eq(1)
    expect(census['no_answer']).to eq(2)
    expect(census['max']).to eq(31_000.0)
  end

  it 'reports the middle and the tail of readings given in the order they were taken' do
    census = ToolTimings.summary([300.0, 100.0, 200.0], %w[a b c])

    expect(census['median']).to eq(200.0)
    expect(census['p90']).to eq(300.0)
  end

  # The sleep is 200 ms, so a reading under 190 lost time and a reading over 1,000 gained it: the first would be a
  # clock that started late, the second one that started before the call, which is what reporting the interpreter's
  # start as the call's cost would look like.
  it 'takes a reading of a call whose length it knows' do
    milliseconds, answer = ToolTimings.reading('sleep 0.2; :slept')

    expect(answer).to eq(':slept')
    expect(milliseconds).to be_between(190, 1_000)
  end

  it 'refuses a count of zero, naming the option, rather than printing a census it never took' do
    output, status = census('--samples', '0')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('--samples')
    expect(output).not_to include('readings,')
  end

  it 'refuses a count below zero the same way' do
    output, status = census('--samples', '-1')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('--samples')
    expect(output).not_to include('readings,')
  end

  # The option without its value is refused by the same shape as the count it cannot use, so a reader of the workflow
  # log sees one line naming the option rather than the parser's trace.
  it 'refuses the option given no value, naming it' do
    output, status = census('--samples')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('--samples')
  end

  # The control, so the guard above refuses the counts it cannot use rather than every count: the reading is taken and
  # the line it prints carries the count.
  it 'reads the count it was given, and prints the census of it' do
    output, status = census('--samples', '1', '--call', 'uptime')

    expect(status).to be_success, output
    expect(output).to include('uptime: 1 readings,')
  end

  # The census is proved against the counts it cannot use and silent about the arguments it cannot read: an argument
  # left in `ARGV` was dropped, and the whole census ran and exited 0, which reads as the readings having been taken.
  it 'refuses an argument that is not one of its options, rather than printing the census' do
    output, status = census('/nonexistent-arg')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('tool_timings: /nonexistent-arg is not an option (--samples N, --call NAME, --json)')
    expect(output).not_to include('readings, median')

    output, status = census('--help')

    expect(status).to be_success, output
    expect(output).to include('usage: ruby script/tool_timings.rb')
  end
end
