# frozen_string_literal: true

require 'spec_helper'

# The instrument every fault test plants with: it answers a text with one phrase replaced and refuses the two ways a
# plant misses. An instrument lands with a test that feeds it a known fault, so the three cases below are the faults
# this one exists to report: a phrase the text does not carry, a phrase it carries twice, and the one it carries once,
# which is the only case that answers anything.
RSpec.describe Plant do
  it 'answers the text with its one occurrence replaced' do
    expect(described_class.plant('one two three', 'two', 'TWO')).to eq('one TWO three')
  end

  # The case the README's support line caught: `sub` alone answers the text unchanged here, and the example built on it
  # reads a document nothing touched.
  it 'refuses a phrase the text does not carry' do
    expect { described_class.plant('one two three', 'four', 'FOUR') }
      .to raise_error(Plant::Missed, /"four" stands 0 times/)
  end

  # The case the claim 1 sentence caught: the phrase is there, so `sub` answers something, and it is the wrong line.
  it 'refuses a phrase standing twice rather than planting into the first' do
    expect { described_class.plant("a b\na c\n", 'a', 'A') }
      .to raise_error(Plant::Missed, /"a" stands 2 times/)
  end
end
