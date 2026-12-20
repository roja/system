# frozen_string_literal: true

require 'pathname'

LIB = Pathname.new(__FILE__).join('..', '..', 'lib').expand_path
$LOAD_PATH.unshift(LIB.to_s) unless $LOAD_PATH.include?(LIB.to_s)

require 'system'

# Tests are grouped in tiers by tag, so the fast tier stays a loop a contributor can run between edits:
#
#   bundle exec rspec                          # fast, the loop
#   SPEC_TIERS=fast,slow bundle exec rspec     # fast and slow, which is everything CI runs
#
# `:slow` marks an example that starts a child process to run this repository's own tooling: a check under `script/`, a
# gem build, an install. Each costs seconds where an example of the library costs a millisecond or two, and a failure in
# one is a fault in the tool rather than in the library, so those wait for the run that has the time and the fast tier,
# which holds every example of the library itself, keeps the loop under its fifteen-second budget. The tag is on the
# group rather than the file, and two shapes carry it beside the checks: the example that waits out a child's deadline,
# which is the only thing in the suite that sleeps on purpose, and the ones that read the release procedure. The filter
# applies to a file named on the command line too, so running one of those files means `SPEC_TIERS=fast,slow`.
RSpec.configure do |config|
  config.expect_with(:rspec) { |expectations| expectations.syntax = :expect }
  config.mock_with(:rspec) { |mocks| mocks.verify_partial_doubles = true }
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  tiers = ENV.fetch('SPEC_TIERS', 'fast').split(',')
  config.filter_run_excluding :slow unless tiers.include?('slow')
end

Dir[Pathname.new(__FILE__).join('..', 'support', '**', '*').expand_path].each { |filename| require filename }
