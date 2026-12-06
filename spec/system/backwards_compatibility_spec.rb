# frozen_string_literal: true

require 'spec_helper'

RSpec.describe HostSystem do
  it 'is the System class, for 0.1.0 compatibility' do
    expect(HostSystem).to equal System
  end
end

RSpec.describe System do
  # A deprecation warning belongs to the caller's warning settings: Ruby silences the `:deprecated` category where the
  # caller has, and the line it names is the one the caller wrote rather than one inside this library.
  describe 'the deprecation warning' do
    # The warning is said once per call per process, so an example starts by forgetting what the last one said.
    before { System.instance_variable_set(:@deprecated, {}) }

    around do |example|
      before = Warning[:deprecated]
      example.run
    ensure
      Warning[:deprecated] = before
    end

    it 'says nothing where the caller has turned the deprecated category off' do
      Warning[:deprecated] = false

      expect { System.operating_system }.not_to output.to_stderr
    end

    it 'names the line the caller wrote, not one inside this library' do
      Warning[:deprecated] = true

      expect { System.operating_system }.to output(/backwards_compatibility_spec\.rb:\d+/).to_stderr
    end
  end

  describe '.os' do
    it 'delegates to System::OS.name' do
      allow(System::OS).to receive(:name).and_return(:mock_response)

      expect(System.os).to eq :mock_response
    end
  end

  describe '.java?' do
    it 'delegates to System::Ruby.java?' do
      allow(System::Ruby).to receive(:java?).and_return(:mock_response)

      expect(System.java?).to eq :mock_response
    end
  end

  describe '.jruby?' do
    it 'delegates to System::Ruby.jruby?' do
      allow(System::Ruby).to receive(:jruby?).and_return(:mock_response)

      expect(System.jruby?).to eq :mock_response
    end
  end
end
