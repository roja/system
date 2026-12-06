require 'pathname'

__LIB__ = Pathname.new(__FILE__).join('..', '..', 'lib').expand_path
$:.unshift(__LIB__.to_s) unless $:.include?(__LIB__.to_s)

require 'system'

# Tests are grouped in tiers by tag, so the fast tier stays under its time budget and the
# expensive ones run when the paths they cover change, or nightly:
#
#   bundle exec rspec                          # fast
#   SPEC_TIERS=fast,slow bundle exec rspec     # fast and slow
#   SPEC_TIERS=fast,slow,nightly bundle exec rspec  # everything
RSpec.configure do |config|
  config.expect_with(:rspec) { |expectations| expectations.syntax = :expect }
  config.mock_with(:rspec) { |mocks| mocks.verify_partial_doubles = true }
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  tiers = ENV.fetch('SPEC_TIERS', 'fast').split(',')
  config.filter_run_excluding :slow unless tiers.include?('slow')
  config.filter_run_excluding :nightly unless tiers.include?('nightly')
end

Dir[Pathname.new(__FILE__).join('..', 'support', '**', '*').expand_path].sort.each { |filename| require filename }
