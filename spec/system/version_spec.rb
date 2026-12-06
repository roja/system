# frozen_string_literal: true

require 'spec_helper'

RSpec.describe System::VERSION do
  it 'is a valid gem version' do
    expect(System::VERSION).to match(/\A\d+(\.\d+)*\z/)
  end

  it 'matches the version the gemspec ships' do
    gemspec_path = Pathname.new(__FILE__).join('..', '..', '..', 'system.gemspec').expand_path

    expect(Gem::Specification.load(gemspec_path.to_s).version.to_s).to eq System::VERSION
  end
end
