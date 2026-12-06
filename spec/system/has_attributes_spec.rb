# frozen_string_literal: true

require 'spec_helper'

# `attribute` documents two options and could not be given either: it read an undefined local where the options should
# have been, so every attribute got a getter and a setter whatever the caller asked for. `update_attributes` wrote
# through whatever it was given, private writers included.
RSpec.describe System::Helpers::HasAttributes do
  # A class of the shape the helper documents, built per example so nothing is defined globally.
  def model(&body)
    Class.new do
      include System::Helpers::HasAttributes

      class_eval(&body) if body
    end
  end

  it 'gives an attribute a getter and a setter when nothing is asked for' do
    klass = model { attribute(:name) }
    subject = klass.new

    subject.name = 'Ezio'

    expect(subject.name).to eq('Ezio')
  end

  it 'leaves out the setter when the options ask for a getter only' do
    klass = model { attribute(:name, :setter => false) }

    expect(klass.new).to respond_to(:name)
    expect(klass.new).to_not respond_to(:name=)
  end

  it 'leaves out the getter when the options ask for a setter only' do
    klass = model { attribute(:name, :getter => false) }

    expect(klass.new).to_not respond_to(:name)
    expect(klass.new).to respond_to(:name=)
  end

  # The block is what a caller uses to normalise a value on the way in, which is the pair of options above's only
  # documented use.
  it 'passes the options to the block beside the value' do
    klass = model do
      attribute(:name, :suffix => 'Auditore') { |value, options| "#{value} #{options.fetch(:suffix)}" }
    end
    subject = klass.new

    subject.name = 'Ezio'

    expect(subject.name).to eq('Ezio Auditore')
  end

  it 'updates the attributes it is given through their own setters' do
    klass = model { attribute(:name) }
    subject = klass.new

    subject.update_attributes(:name => 'Ezio')

    expect(subject.name).to eq('Ezio')
  end

  # A writer the class kept to itself is not one an attributes hash gets to reach: `send` would, and the hash may come
  # from anywhere.
  it 'refuses a writer the class keeps private' do
    klass = model do
      attribute(:name, :setter => false)

      private

      writer = proc { |value| @name = value }
      define_method(:name=, &writer)
    end

    expect { klass.new.update_attributes(:name => 'Ezio') }.to raise_error(NoMethodError)
  end
end
