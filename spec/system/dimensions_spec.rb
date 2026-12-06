# frozen_string_literal: true

require 'spec_helper'

class HashLike
  def initialize(attributes = {})
    @attributes = attributes
  end

  def to_h
    @attributes.to_h
  end
end

RSpec.describe System::Dimensions do
  describe '#initialize' do
    context 'when no arguments are given' do
      let(:instance) { described_class.new }

      it 'has correct inital attributes' do
        expect(instance.width).to eq(0)
        expect(instance.height).to eq(0)
      end
    end

    context 'when an object responding to #to_h is given' do
      let(:argument) { HashLike.new(:width => 123, :height => 234) }
      let(:instance) { described_class.new(argument) }

      it 'updates the attributes' do
        expect(instance.width).to eq(123)
        expect(instance.height).to eq(234)
      end
    end

    context 'when any other object is given' do
      it 'raises an error' do
        expect { described_class.new(:foobar) }.to raise_error(NoMethodError)
      end
    end
  end

  # A caller reading a size out of text passes Strings, and each attribute coerces to an Integer rather than keeping
  # what it was given.
  describe 'attributes given as text' do
    let(:instance) { described_class.new(:width => '1280', :height => '800') }

    it 'coerces each one to an Integer' do
      expect([instance.width, instance.height]).to eq([1280, 800])
    end

    it 'prints them as the size they are' do
      expect(instance.to_s).to eq('1280x800')
    end
  end

  describe '#width' do
    subject { instance.width }

    let(:instance) { described_class.new }

    it { is_expected.to eq(0) }
  end

  describe '#width=' do
    it 'sets the attribute' do
      subject.width = 123

      expect(subject.width).to eq(123)
    end
  end

  describe '#height' do
    subject { instance.height }

    let(:instance) { described_class.new }

    it { is_expected.to eq(0) }
  end

  describe '#height=' do
    it 'sets the attribute' do
      subject.height = 123

      expect(subject.height).to eq(123)
    end
  end

  context 'conversion methods' do
    let(:instance) { described_class.new(:width => 123, :height => 234) }

    describe '#to_s' do
      it 'returns the dimensions as a String' do
        expect(instance.to_s).to eq('123x234')
      end
    end

    describe '#to_a' do
      it 'returns the dimensions as an Array' do
        expect(instance.to_a).to eq([123, 234])
      end
    end

    describe '#to_h' do
      it 'returns the dimensions as a Hash' do
        expect(instance.to_h).to eq(:width => 123, :height => 234)
      end
    end
  end
end
