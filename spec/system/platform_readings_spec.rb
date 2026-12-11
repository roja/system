# frozen_string_literal: true

require 'spec_helper'

# The comparison the platform examples use for a live figure, with a fabricated pair of readings rather than a host. An
# instrument that cannot fail is not one, so these examples hand it a figure that rose, a figure that fell, and an
# answer outside the bound, and check what it reports for each. The figures are whole numbers so that the expected
# bound can be written exactly; what a real host reports is a Float, and the arithmetic is the same.
RSpec.describe PlatformReadings do
  # The comparison is an instance method of whatever asks a host a question, so the example makes one an object.
  let(:reader) { Object.new.extend(described_class) }

  # A host whose figure moves: each call answers the next reading, so the pair taken around this library's own read is
  # the range the example means to bound.
  def reading(*answers)
    queue = answers.dup

    -> { queue.shift }
  end

  it 'bounds an answer between two readings, not at a distance from one' do
    expect(reader.between_platform_readings(reading(10, 14), 1) { 12 }).to eq([[12, 9, 15]])
  end

  it 'bounds an answer the host moved downwards past' do
    expect(reader.between_platform_readings(reading(14, 13), 1) { 13 }).to eq([[13, 12, 15]])
  end

  it 'bounds every figure it is given, one triple each' do
    platform = -> { [20, 10, 5] }

    expect(reader.between_platform_readings(platform, 1) { [22, 8, 6] })
      .to eq([[22, 19, 21], [8, 9, 11], [6, 4, 6]])
  end

  it 'reports a fault outside the two readings, which is what makes it a comparison' do
    (ours, low, high), = reader.between_platform_readings(reading(10, 14), 1) { 20 }

    expect(ours).not_to be_between(low, high)
  end

  # A tool that states nothing is the case this comparison cannot speak about, and the answer it used to give was an
  # empty list of bounds. One caller iterated over that list, compared no figure and reported a pass; the three that
  # read a bound out of it failed in the destructuring instead, which blames the example rather than the tool. So each
  # way an answer goes missing is refused here, in the words of what was missing.
  it 'refuses a platform that stated nothing before this library was asked' do
    expect { reader.between_platform_readings(reading(nil, 14), 1) { 12 } }
      .to raise_error(PlatformReadings::NotComparable, /stated nothing before/)
  end

  it 'refuses a platform that stated nothing after this library was asked' do
    expect { reader.between_platform_readings(reading(10, nil), 1) { 12 } }
      .to raise_error(PlatformReadings::NotComparable, /stated nothing after/)
  end

  # Two readings of different lengths are two different questions, and `zip` is driven by the list it is called on: the
  # figures the two happen to share were bounded and the rest were dropped, so the answer looked compared when a figure
  # the platform stated had never been read. A shorter answer than a reading is the same fault from the other side.
  it 'refuses two readings that state a different number of figures' do
    expect { reader.between_platform_readings(reading([10], [10, 14]), 1) { [12, 13] } }
      .to raise_error(PlatformReadings::NotComparable, /cannot be paired/)
  end

  it 'refuses an answer that states a different number of figures from the readings' do
    expect { reader.between_platform_readings(reading([10, 14], [10, 14]), 1) { 12 } }
      .to raise_error(PlatformReadings::NotComparable, /library answers 1/)
  end

  it 'reads the platform on both sides of this library, in that order' do
    asked = []
    platform = lambda do
      asked << :platform
      asked.size
    end

    reader.between_platform_readings(platform, 0) do
      asked << :ours
      2
    end

    expect(asked).to eq(%i[platform ours platform])
  end
end
