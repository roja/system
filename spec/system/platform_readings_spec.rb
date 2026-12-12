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

  # A table is the other shape a platform's answer takes: two columns, of which one names the row and the other is the
  # fact compared. It is fed here the two faults a mount table can carry, a name in the wrong column and a figure in
  # the wrong unit, because both pass a comparison that only checks the key.
  it 'reports a table whose compared column holds the row that names it' do
    ours = { '/' => '/dev/sda1', '/boot' => '/dev/sda2' }
    theirs = { '/' => '/', '/boot' => '/dev/sda2' }

    expect(reader.agreed_table(ours, theirs, 'device')).to eq([['/', '/dev/sda1', '/']])
  end

  it 'reports a figure the platform states in a different unit' do
    ours = { '/' => 1024, '/boot' => 1_048_576 }
    theirs = { '/' => 1_048_576, '/boot' => 1_048_576 }

    expect(reader.agreed_table(ours, theirs, 'size')).to eq([['/', 1024, 1_048_576]])
  end

  # A table that states a whole number of blocks rounds the figure it cannot state exactly, so the slack is the one
  # block that printing rounds away and no more: a figure inside it passes, a factor of the unit away does not.
  it 'allows the block a table rounds away, and no more' do
    ours = { '/boot/efi' => 109_395_968 }
    theirs = { '/boot/efi' => 109_395_456 }

    expect(reader.agreed_table(ours, theirs, 'size', :slack => 1024)).to eq([])
    expect(reader.agreed_table({ '/' => 106_832 }, { '/' => 109_395_456 }, 'size', :slack => 1024))
      .to eq([['/', 106_832, 109_395_456]])
  end

  # The platform lists filesystems this library leaves out, and one it lists is compared while one it does not is not:
  # a row only one side names says nothing about the other side's answer.
  it 'compares only the rows both tables name' do
    expect(reader.agreed_table({ '/' => 'a' }, { '/' => 'a', '/proc' => 'proc' }, 'device')).to eq([])
  end

  # A table compared against a table it shares no row with has compared nothing, and reporting that as a pass is the
  # fault this comparison exists to refuse: two runs on different hosts, or a parse that lost its first column.
  it 'refuses two tables that name no row in common' do
    expect { reader.agreed_table({ '/' => 'a' }, { '/proc' => 'proc' }, 'device') }
      .to raise_error(PlatformReadings::NotComparable, /name no row in common/)
  end

  # A figure the platform states once and again, where the second statement is a different figure, is not a figure
  # fixed at the moment it describes: a dataset of a pool states its size as its own used plus the pool's free, so a
  # write anywhere in the pool moves it. Holding this library to one of the two statements compares two moments, and
  # the row that moved has to be left out rather than either moment made the answer.
  it 'leaves out a point whose figure moved between the two readings, and holds the ones at rest' do
    ours = { '/' => 4_096, '/boot' => 1_048_576, '/pool' => 144_669_933_568 }
    before = { '/' => 4_096, '/boot' => 1_048_576, '/pool' => 144_669_933_568 }
    after = { '/' => 4_096, '/boot' => 1_048_576, '/pool' => 144_663_047_680 }

    expect(reader.agreed_table_between_readings(ours, before, after, 'size', :slack => 1024)).to eq([])
  end

  # The teeth of comparing a size are the unit: a count of blocks taken for bytes is a factor of 1024 out, and a bound
  # widened to cover a figure that moves is the way a flaky example is usually made to pass. So the bound stays the one
  # block printing rounds away, and a figure half a megabyte out, which a bound widened by the 768 KiB this box moved
  # by would swallow, is still reported.
  it 'still reports a point at rest that is a factor of 1024 out, and one half a megabyte out' do
    theirs = { '/' => 109_395_456, '/boot/efi' => 109_395_456 }
    ours = { '/' => 106_832, '/boot/efi' => 108_871_168 }

    expect(reader.agreed_table_between_readings(ours, theirs, theirs.dup, 'size', :slack => 1024))
      .to eq([['/', 106_832, 109_395_456], ['/boot/efi', 108_871_168, 109_395_456]])
  end

  # A host whose figures move for every point it states has nothing this comparison can speak about, and one that
  # moves for half of them is on its way there: an answer reported as a pass because the points that would have
  # disagreed were left out is the fault this instrument exists to refuse, so the points at rest have to outnumber the
  # ones that moved.
  it 'refuses a table that moved for as many points as it held at rest' do
    before = { '/' => 100, '/pool' => 200 }
    after = { '/' => 110, '/pool' => 200 }

    expect { reader.agreed_table_between_readings({ '/' => 100, '/pool' => 200 }, before, after, 'size') }
      .to raise_error(PlatformReadings::NotComparable, /moved/)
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
