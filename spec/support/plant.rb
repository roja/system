# frozen_string_literal: true

# A deliberate fault, planted where one phrase carries it and nowhere else.
#
# A fault test is an instrument, and an instrument fed a fault it never receives reports a pass. `text.sub('a', 'b')`
# answers the text unchanged when `a` is not there, so the example runs against the real document and passes for exactly
# the reason it exists to refute; and a phrase standing twice is replaced where it first appears, which may be a line
# the example is not about. Both have happened: a plant of `on Linux, macOS and Windows` went into the README's support
# line rather than into the sentence beside it, and the example answered an empty list of faults.
#
#   Plant.plant(page, '15 of 15 cells', '12 of 12 cells')
#
# Answers the text with its one occurrence replaced, and raises rather than planting somewhere the example is not
# reading. A plant that has to change every occurrence is a rewrite of a document rather than a fault in it, and stays a
# `gsub` at the line that means it.
module Plant
  # A fault the text cannot carry: the phrase is absent, or it stands more than once and the plant would land on one of
  # them by position rather than by meaning.
  class Missed < StandardError; end

  # The text with `from` replaced by `to`, or nothing at all. The count is of what the text carries, so the message says
  # which of the two ways the plant missed rather than only that it did.
  def self.plant(text, from, to)
    count = text.scan(Regexp.new(Regexp.escape(from))).length
    raise Missed, "#{from.inspect} stands #{count} times in the text, so nothing was planted" unless count == 1

    text.sub(from, to)
  end
end
