# frozen_string_literal: true

require 'spec_helper'

RSpec.shared_examples 'a System::Ruby class method' do |method_name|
  const_name = "RUBY_#{method_name.upcase}"

  describe ".#{method_name}" do
    subject { described_class.send(method_name) }

    context 'when the constant is defined' do
      before { stub_const(const_name, 'Foobar') }

      it { is_expected.to eq('Foobar') }
    end

    context 'when the constant is undefined' do
      before { hide_const(const_name) }

      it { is_expected.to eq(nil) }
    end
  end

  describe ".#{method_name}?" do
    subject { described_class.send("#{method_name}?") }

    context 'when the constant is defined' do
      before { stub_const(const_name, 'Foobar') }

      it { is_expected.to eq(true) }
    end

    context 'when the constant is undefined' do
      before { hide_const(const_name) }

      it { is_expected.to eq(false) }
    end
  end
end

RSpec.describe System::Ruby do
  it_behaves_like 'a System::Ruby class method', 'copyright'
  it_behaves_like 'a System::Ruby class method', 'description'
  it_behaves_like 'a System::Ruby class method', 'engine'
  it_behaves_like 'a System::Ruby class method', 'patchlevel'
  it_behaves_like 'a System::Ruby class method', 'platform'
  it_behaves_like 'a System::Ruby class method', 'revision'
  it_behaves_like 'a System::Ruby class method', 'release_date'
  it_behaves_like 'a System::Ruby class method', 'version'

  # 0.1.3 documented an Integer and returned whatever the interpreter defined. Every Ruby this gem supports defines a
  # String, which is the type the method now documents, and a caller comparing it to a number would have been wrong
  # on every one of them.
  describe '.revision' do
    it 'reports the revision as a String on an interpreter that reports one' do
      expect(described_class.revision).to be_a(String)
    end
  end

  # The interpreter reports the version of the engine it runs, which is not the Ruby language version on JRuby.
  describe '.engine_version' do
    it 'reports the version the interpreter was built as' do
      stub_const('RUBY_ENGINE_VERSION', '3.4.13')

      expect(described_class.engine_version).to eq('3.4.13')
      expect(described_class.engine_version?).to be(true)
    end

    it 'answers nil on an interpreter that does not report one' do
      hide_const('RUBY_ENGINE_VERSION')

      expect(described_class.engine_version).to be_nil
      expect(described_class.engine_version?).to be(false)
    end
  end

  describe '#name' do
    subject { described_class.name }

    context 'when RUBY_ENGINE is nil' do
      before { hide_const('RUBY_ENGINE') }

      it { is_expected.to eq(nil) }
    end

    context 'when RUBY_ENGINE is not nil' do
      # RUBY_ENGINE says "ruby" on MRI, and 0.1.3 published the interpreter's own name for it.
      context "and it is 'ruby'" do
        before { stub_const('RUBY_ENGINE', 'ruby') }

        it { is_expected.to eq(:mri) }
      end

      context "and it is 'truffleruby'" do
        before { stub_const('RUBY_ENGINE', 'truffleruby') }

        it { is_expected.to eq(:truffleruby) }
      end

      context "and it is 'mruby'" do
        before { stub_const('RUBY_ENGINE', 'mruby') }

        it { is_expected.to eq(:mruby) }
      end

      context "and it is 'jruby'" do
        before { stub_const('RUBY_ENGINE', 'jruby') }

        it { is_expected.to eq(:jruby) }
      end

      context "and it is 'rbx'" do
        before { stub_const('RUBY_ENGINE', 'rbx') }

        it { is_expected.to eq(:rubinius) }
      end

      context "and it is 'maglev'" do
        before { stub_const('RUBY_ENGINE', 'maglev') }

        it { is_expected.to eq(:maglev) }
      end
    end

    # The engine is fixed when the interpreter is built, so the name is read once per process: a second call answers
    # what the first read, whatever the engine is restated as in between. A caller pays for the read once, and a host
    # is presented by a fresh interpreter rather than by this one.
    it 'answers the name it read first, however the interpreter is restated' do
      stub_const('RUBY_ENGINE', 'ruby')

      expect(described_class.name).to eq(:mri)

      stub_const('RUBY_ENGINE', 'jruby')

      expect(described_class.name).to eq(:mri)
    end
  end

  describe '#language' do
    subject { described_class.language }

    context 'when RUBY_ENGINE is nil' do
      before { hide_const('RUBY_ENGINE') }

      it { is_expected.to eq(nil) }
    end

    context 'when RUBY_ENGINE is not nil' do
      context "and it is 'ruby'" do
        before { stub_const('RUBY_ENGINE', 'ruby') }

        it { is_expected.to eq(:c) }
      end

      context "and it is 'mruby'" do
        before { stub_const('RUBY_ENGINE', 'mruby') }

        it { is_expected.to eq(:c) }
      end

      context "and it is 'jruby'" do
        before { stub_const('RUBY_ENGINE', 'jruby') }

        it { is_expected.to eq(:java) }
      end

      context "and it is 'rbx'" do
        before { stub_const('RUBY_ENGINE', 'rbx') }

        it { is_expected.to eq(:cpp) }
      end

      context "and it is 'maglev'" do
        before { stub_const('RUBY_ENGINE', 'maglev') }

        it { is_expected.to eq(:smalltalk) }
      end
    end

    # The language follows the name, so it is read once per process with it: the scan that answers it costs four objects
    # a call, and the two predicates a caller puts in a loop read it through. A restated engine cannot change it, and
    # only a fresh interpreter can present another one.
    it 'answers the language it read first, however the interpreter is restated' do
      stub_const('RUBY_ENGINE', 'ruby')

      expect(described_class.language).to eq(:c)

      stub_const('RUBY_ENGINE', 'jruby')

      expect(described_class.language).to eq(:c)
      expect(described_class.java?).to be(false)
    end
  end

  # The three the README shows a reader putting anywhere. Each answers through the language the interpreter was built
  # in, so a predicate read off the engine's own name answers false about a JRuby host while every other answer agrees
  # with the platform it ran on.
  describe 'the language predicates' do
    it 'answers jruby? on an interpreter built on the JVM' do
      stub_const('RUBY_ENGINE', 'jruby')

      expect(described_class.jruby?).to be(true)
      expect(described_class.java?).to be(true)
      expect(described_class.ruby?).to be(false)
    end

    it 'answers ruby? on an interpreter built in C' do
      stub_const('RUBY_ENGINE', 'ruby')

      expect(described_class.jruby?).to be(false)
      expect(described_class.java?).to be(false)
      expect(described_class.ruby?).to be(true)
    end

    it 'answers ruby? on an interpreter built in C++' do
      stub_const('RUBY_ENGINE', 'rbx')

      expect(described_class.jruby?).to be(false)
      expect(described_class.ruby?).to be(true)
    end
  end

  # The eight accessors above are held by a stub of the constant each reads, which proves an accessor answers a constant
  # of that name, and only for the one string it is handed. A transformation that is the identity on `'Foobar'` mangles
  # a real answer and stays green, and the documented class is never stated: `patchlevel` answering
  # `RUBY_PATCHLEVEL.to_s` reads `'Foobar'` for the stub and a String on a host. The interpreter states all eight
  # itself, so a child that loads none of this library is asked for them, and what each accessor promises is the value
  # that interpreter reports, of the class it reports.
  describe 'the eight constants the interpreter fixes when it is built' do
    # What the child reports, by the name this module gives each one: the value, and the name of the class it has. An
    # interpreter that does not define a constant states nil, which is the answer the accessor documents for it.
    def stated
      script = <<~RUBY
        require 'json'

        puts JSON.generate(
          %w[RUBY_PLATFORM RUBY_VERSION RUBY_DESCRIPTION RUBY_REVISION RUBY_ENGINE RUBY_RELEASE_DATE RUBY_COPYRIGHT
             RUBY_PATCHLEVEL].to_h do |constant|
            value = Object.const_defined?(constant) ? Object.const_get(constant) : nil

            [constant.delete_prefix('RUBY_').downcase, [value, value.class.name]]
          end
        )
      RUBY

      output, status = InlineScript.run(script)
      raise "the interpreter could not state its own constants: #{output}" unless status.success?

      JSON.parse(output)
    end

    # An answer as the child states one: the value, and the name of the class it has, so a class a method does not
    # document is a disagreement rather than a difference the comparison folds away.
    def answered(name)
      value = described_class.public_send(name)

      [value, value.class.name]
    end

    it 'answers each one as the interpreter states it, with the class it states' do
      skip 'this host cannot read what a child writes' unless ChildOutput.reads?

      disagreed = stated.filter_map do |name, expected|
        mine = answered(name)

        [name, mine, expected] unless mine == expected && described_class.public_send("#{name}?") == !mine.first.nil?
      end

      expect(disagreed).to eq([])
    end
  end
end
