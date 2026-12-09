# frozen_string_literal: true

require 'spec_helper'

require_relative '../../script/tool_timings'

# A census is worth what it counts. These examples feed the summary the readings a deadline decision turns on: one past
# the deadline a cheap source gets, one past the deadline the calls that start an interpreter are given, and one that
# came back with no answer at all, which is the shape a call that timed out has. The last example takes a reading of a
# sleep whose length it knows, which is what says the number is the call's own rather than the interpreter's.
RSpec.describe 'the tool timings census' do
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
end
