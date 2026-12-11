# frozen_string_literal: true

require 'spec_helper'
require 'uri'

# The three facts the gem's own file states to RubyGems and to every reader of its page, and that nothing else in the
# tree reads. A published version cannot be corrected in place, so a line dropped here is not a fault the next commit
# repairs: it is the licence, the MFA requirement for every future release, or a reader's address, gone from what was
# served.
RSpec.describe 'the specification the gem ships' do
  # The specification the gemspec builds, loaded rather than built: `spec/system/version_spec.rb` reads its version the
  # same way, so no example here needs a gem.
  subject(:specification) do
    Gem::Specification.load(Pathname.new(__FILE__).join('..', '..', '..', 'system.gemspec').expand_path.to_s)
  end

  it 'states MIT, the licence this project fixed, rather than no licence at all' do
    expect(specification.license).to eq 'MIT'
  end

  it 'asks RubyGems for MFA on every future release of this gem' do
    expect(specification.metadata['rubygems_mfa_required']).to eq 'true'
  end

  it 'names the source, the changelog and the tracker, each over a scheme a reader can follow' do
    addresses = specification.metadata.values_at('source_code_uri', 'changelog_uri', 'bug_tracker_uri')
    parsed = addresses.map { |address| URI.parse(address) }

    expect(parsed).to all(be_a(URI::HTTPS))
  end
end
