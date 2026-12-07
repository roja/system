# frozen_string_literal: true

# A comparison for a figure that moves while it is being asked. Reading the platform's own tool once and allowing a
# distance from that reading compares two moments: a host whose load rose between them fails a right answer. Reading
# the tool on both sides of this library's answer instead bounds it, and an answer inside the bound is the figure the
# platform reported while it was asked, whatever the host did in between.
module PlatformReadings
  # @param platform [#call] reads the platform's answer, called once before and once after
  # @param slack [Numeric] what the platform's own printing rounds away, added to both ends of the bound
  # @yieldreturn [Numeric, Array<Numeric>] this library's answer, or its answers for several figures
  # @return [Array<Array(Numeric, Numeric, Numeric)>] one `[ours, low, high]` triple per figure
  def between_platform_readings(platform, slack)
    before = Array(platform.call)
    ours = Array(yield)
    after = Array(platform.call)

    before.zip(ours, after).map { |low, mine, high| [mine, [low, high].min - slack, [low, high].max + slack] }
  end
end
