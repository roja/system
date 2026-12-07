# frozen_string_literal: true

require 'pathname'

LIB = Pathname.new(__FILE__).join('..', '..', 'lib').expand_path
$LOAD_PATH.unshift(LIB.to_s) unless $LOAD_PATH.include?(LIB.to_s)

require 'system'

# Tests are grouped in tiers by tag, so the fast tier stays under its time budget and the
# expensive ones run when the paths they cover change:
#
#   bundle exec rspec                          # fast
#   SPEC_TIERS=fast,slow bundle exec rspec     # fast and slow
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
