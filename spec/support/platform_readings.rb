# frozen_string_literal: true

# A comparison for a figure that moves while it is being asked. Reading the platform's own tool once and allowing a
# distance from that reading compares two moments: a host whose load rose between them fails a right answer. Reading
# the tool on both sides of this library's answer instead bounds it, and an answer inside the bound is the figure the
# platform reported while it was asked, whatever the host did in between.
#
# A reading that is missing, or a set of them that states a different number of figures from the answer, is refused
# rather than compared. An empty list of bounds is not a small pass: the one caller that iterated over the list compared
# no figure at all and reported that it had, and the three that read a bound out of it failed in the destructuring,
# which says nothing about the tool that could not answer.
module PlatformReadings
  # The comparison could not be made, and the message says whether the platform stated nothing or the figures could not
  # be paired, rather than the answer standing as one with no bounds behind it.
  class NotComparable < StandardError; end

  # @param platform [#call] reads the platform's answer, called once before and once after
  # @param slack [Numeric] what the platform's own printing rounds away, added to both ends of the bound
  # @yieldreturn [Numeric, Array<Numeric>] this library's answer, or its answers for several figures
  # @return [Array<Array(Numeric, Numeric, Numeric)>] one `[ours, low, high]` triple per figure
  # @raise [NotComparable] where the platform stated nothing, or where the two readings and the answer state a different
  #   number of figures
  def between_platform_readings(platform, slack)
    before = stated(platform, 'before')
    ours = Array(yield)
    after = stated(platform, 'after')

    paired(before, ours, after).map { |low, mine, high| [mine, [low, high].min - slack, [low, high].max + slack] }
  end

  private

  # One reading of the platform, refused where the tool stated nothing: a question it did not answer is not an answer.
  def stated(platform, side)
    reading = Array(platform.call)
    raise NotComparable, "the platform stated nothing #{side} this library was asked" if reading.empty?

    reading
  end

  # The two readings and the answer, paired figure by figure, and refused where they do not state the same number:
  # `zip` is driven by the list it is called on, so a longer reading beside a shorter one bounds the figures they happen
  # to share and drops the rest without saying so.
  def paired(before, ours, after)
    unless [before, ours, after].map(&:length).uniq.one?
      raise NotComparable, "the platform's two readings state #{before.length} and #{after.length} figures and this " \
                           "library answers #{ours.length}, so the figures cannot be paired"
    end

    before.zip(ours, after)
  end
end
