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

  # A comparison for a table: two answers keyed by the same column, where the column beside the key has to be the same
  # figure on both sides. A key only one side names is not compared, because a platform's table lists filesystems this
  # library leaves out and the difference is a fact about the two tables rather than a fault; a table that shares no
  # key with the other is refused, because comparing no row is not a small pass.
  #
  # @param ours [Hash] this library's answer, keyed by the column both tables name
  # @param theirs [Hash] the platform's answer, keyed the same way
  # @param column [String] what the compared column holds, for the words of a refusal
  # @param slack [Numeric] what the platform's own printing rounds away, for a figure it states in whole blocks
  # @return [Array<Array(Object, Object, Object)>] one `[key, ours, theirs]` triple per row the two disagree on
  # @raise [NotComparable] where the two tables name no row in common
  def agreed_table(ours, theirs, column, slack: 0)
    named = ours.keys & theirs.keys
    raise NotComparable, "the two tables name no row in common, so no #{column} was compared" if named.empty?

    named.reject { |key| agreed?(ours[key], theirs[key], slack) }.map { |key| [key, ours[key], theirs[key]] }
  end

  # A comparison for a table whose figures the platform states twice, once on either side of this library's own read.
  # A point that states the same figure both times is holding still, and is compared against the figure the answer
  # between those two readings states. A point that states two figures is one whose size is not fixed at the moment it
  # describes, so it is not the fact these examples test: it is left out rather than held to either statement.
  #
  # The points at rest have to outnumber the ones that moved, because a table whose figures all move has nothing left
  # to compare and would report a pass by comparing nothing, which is the fault `agreed_table` refuses for two tables
  # that share no row.
  #
  # @param ours [Hash] this library's answer, keyed by the column both tables name
  # @param before [Hash] the platform's table, read before this library was asked
  # @param after [Hash] the platform's table, read after this library was asked
  # @param column [String] what the compared column holds, for the words of a refusal
  # @param slack [Numeric] what the platform's own printing rounds away, for a figure it states in whole blocks
  # @return [Array<Array(Object, Object, Object)>] one `[key, ours, theirs]` triple per row the two disagree on
  # @raise [NotComparable] where the platform held still for no more points than it moved, or where the points at rest
  #   name no row in common with this library's answer
  def agreed_table_between_readings(ours, before, after, column, slack: 0)
    named = before.keys & after.keys
    at_rest, moved = named.partition { |key| agreed?(before[key], after[key], slack) }

    if at_rest.size <= moved.size
      raise NotComparable, "the platform's two readings moved #{moved.size} of the #{named.length} #{column}s it " \
                           "states and held still for #{at_rest.size}, so the #{column}s at rest do not outnumber " \
                           'the ones that moved'
    end

    agreed_table(ours, after.slice(*at_rest), column, :slack => slack)
  end

  private

  # Two figures agree when they are the same one, or when they are numbers one printing unit apart rather than a
  # different figure: a table that states a whole number of blocks rounds what it cannot state exactly, and the slack
  # is that block. A figure in another unit is a factor of the unit away, so it stays outside the slack.
  def agreed?(mine, theirs, slack)
    return mine == theirs if slack.zero?

    mine.is_a?(Numeric) && theirs.is_a?(Numeric) && (mine - theirs).abs <= slack
  end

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
