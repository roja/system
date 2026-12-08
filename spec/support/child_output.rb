# frozen_string_literal: true

require 'rbconfig'

# Whether this host can read what a child writes.
#
# JRuby on Windows cannot: it starts the child and keeps none of the redirect it is given, and the pipe of the child's
# own that does hold the answer never reports a byte of it, so the library refuses there and answers nil. An example
# that states a read of a child's output asks this first, so a host that cannot read one states that gap rather than
# asserting a read that cannot happen. That covers the examples that read a platform tool through this library and the
# ones that read it directly, since neither route reports a byte on such a host.
module ChildOutput
  # A child that answers one number is the smallest read that shows whether a host delivers one, and the answer is a
  # fact about the host, so it is asked once.
  def self.reads?
    return @reads if defined?(@reads)

    @reads = !System::Helpers::Child.run(RbConfig.ruby, '-e', 'print 42', :deadline => 30).nil?
  end
end
