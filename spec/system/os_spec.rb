require 'spec_helper'

# Callers start with `System::OS.name` and then ask one of the name predicates, so the class-based OS
# hierarchy has to answer both with the 0.1.3 results.
RSpec.describe System::OS do
  # The names 0.1.3 documented. A host outside this list answers :unknown, which is why it is not asserted on.
  names = %i[linux windows solaris bsd osx darwin].freeze

  describe '.name' do
    it 'names the host operating system with a Symbol' do
      expect(described_class.name).to be_a(Symbol)
    end

    it 'names it with one of the 0.1.3 symbols' do
      expect(names + [:unknown]).to include(described_class.name)
    end
  end

  describe 'the name predicates' do
    it 'answers every one of them' do
      missing = names.reject { |name| described_class.respond_to?("#{name}?") }

      expect(missing).to be_empty
    end

    it 'answers true only for the host name' do
      answers = names.map { |name| [name, described_class.public_send("#{name}?")] }

      expect(answers.to_h).to eq(names.to_h { |name| [name, described_class.name == name] })
    end
  end
end
