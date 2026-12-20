# frozen_string_literal: true

require 'rspec/core/formatters/base_formatter'

# The output a passing run deserves: the summary, and nothing for each example it passed.
#
# A dot per example is a byte per example, and this suite runs some six hundred of them, so the progress formatter spends
# most of its output saying what the count at the end says in one line. A contributor reading a green run wants the
# count, the time and the seed, and a failing run wants the example that failed, its message and its backtrace. RSpec
# already formats both: the failures come from `dump_failures`, the tail from `dump_summary` and `seed`. Registering only
# those three sends every other notification nowhere, and each of the three prints a line RSpec built, so a failure reads
# the same here as under the progress formatter.
#
# The three methods are stated rather than inherited from `BaseTextFormatter`, because registering a formatter merges the
# notifications of every class above it: a subclass of that formatter is subscribed to `dump_pending` and `message` as
# well, whatever its own `register` line says, and the pending list is a page of text on every host that is not Windows.
# The count it holds stays in the summary, and the documentation formatter the JRuby on Windows job runs still prints each
# example as it starts, which is what the log of a run that wedged is read for.
class QuietFormatter < RSpec::Core::Formatters::BaseFormatter
  RSpec::Core::Formatters.register self, :dump_failures, :dump_summary, :seed

  def dump_failures(notification)
    return if notification.failure_notifications.empty?

    output.puts notification.fully_formatted_failed_examples
  end

  def dump_summary(summary)
    output.puts summary.fully_formatted
  end

  def seed(notification)
    return unless notification.seed_used?

    output.puts notification.fully_formatted
  end
end
