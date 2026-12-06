require 'spec_helper'

RSpec.describe System::CPU do
  describe '.count' do
    # Callers put the answer in a numeric setting (a thread pool size, a ratio) without checking it, so it has to
    # be a positive Integer on every supported host rather than an exception or a guessed 1.
    it 'counts the CPUs as a positive Integer' do
      expect(described_class.count).to be_a(Integer).and be > 0
    end
  end
end
