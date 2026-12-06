# frozen_string_literal: true

require 'spec_helper'

# The contract a 0.1.3 caller holds: the examples the published README shows and the answers its own probe reports.
# Each example pins one of them, so a change that would break a working 0.1.3 call fails here first. A difference that
# is intended is a line in the CHANGELOG.
RSpec.describe 'the 0.1.3 contract' do
  # The host the gem is told about, so the same table runs on every runner rather than on the one the suite runs on.
  def host(platform, host_os: nil, build_vendor: nil)
    System::OS.detect(:platform => platform, :host_os => host_os, :build_vendor => build_vendor)
  end

  # Present a host to the whole namespace, which is how the name, the flavour and the predicates are read.
  def presenting(type)
    allow(System::OS).to receive(:current).and_return(type)
  end

  describe 'the OS constants' do
    # 0.1.3 published these seven as Symbols, and a caller writes them into a comparison or a case statement.
    it 'are the Symbols 0.1.3 published' do
      constants = [System::OS::Unknown, System::OS::Linux, System::OS::Windows, System::OS::Solaris, System::OS::BSD,
                   System::OS::OSX, System::OS::Darwin]

      expect(constants).to eq(%i[unknown linux windows solaris bsd osx darwin])
    end
  end

  describe 'the documented comparisons' do
    before { presenting(System::OS::Types::OSX) }

    # `System::OS.name == System::OS::OSX` is 0.1.3's own example, and it answers false the moment a constant is a
    # class rather than the Symbol the name is.
    it 'answers true for the name against its own constant' do
      expect(System::OS.name).to eq(:osx)
      expect(System::OS.name == System::OS::OSX).to be(true)
    end

    it 'matches in a case statement over the name' do
      answer = case System::OS.name
               when System::OS::Linux then :linux
               when System::OS::OSX then :osx
               end

      expect(answer).to eq(:osx)
    end

    # The other side of the same question, written against the type the host answers with.
    it 'answers true for the current type against its own constant' do
      expect(System::OS.current == System::OS::OSX).to be(true)
    end
  end

  describe 'the BSD family' do
    %w[amd64-freebsd14 x86_64-openbsd7.5 x86_64-netbsd].each do |platform|
      it "names #{platform} :bsd, as 0.1.3 did" do
        presenting(host(platform))

        expect(System::OS.name).to eq(:bsd)
        expect(System::OS.bsd?).to be(true)
        expect(System::OS.unix?).to be(true)
      end
    end

    # The name folds the family together, so the flavour is how a caller tells them apart.
    it 'names the flavour the family folds together' do
      flavours = %w[amd64-freebsd14 x86_64-openbsd7.5 x86_64-netbsd].map { |platform| host(platform).flavour }

      expect(flavours).to eq(%i[freebsd openbsd netbsd])
    end
  end

  describe 'Cygwin' do
    # 0.1.3 answered :windows here, because its ladder matched /win/ and "cygwin" holds it.
    it 'answers :windows for the name and :cygwin for the flavour' do
      presenting(host('i386-cygwin'))

      expect(System::OS.name).to eq(:windows)
      expect(System::OS.windows?).to be(true)
      expect(System::OS.flavour).to eq(:cygwin)
      expect(System::OS.cygwin?).to be(true)
      expect(System::OS.unix?).to be(true)
    end
  end

  describe 'the Ruby interpreter' do
    # 0.1.3 named the interpreter the engine reports, and RUBY_ENGINE says "ruby" on MRI.
    it 'names MRI :mri' do
      stub_const('RUBY_ENGINE', 'ruby')

      expect(System::Ruby.name).to eq(:mri)
    end

    # 0.1.3 read this off the interpreter's own constants through the RUBY_* loop, and every supported Ruby defines it.
    it 'answers the engine version 0.1.3 read from the interpreter' do
      stub_const('RUBY_ENGINE_VERSION', '3.4.13')

      expect(System::Ruby.engine_version).to eq('3.4.13')
      expect(System::Ruby.engine_version?).to be(true)
    end

    it 'answers no engine version on an interpreter that does not report one' do
      hide_const('RUBY_ENGINE_VERSION')

      expect(System::Ruby.engine_version).to be_nil
      expect(System::Ruby.engine_version?).to be(false)
    end
  end

  describe 'the CPU count' do
    it 'answers a positive Integer from both names, and never more usable than installed' do
      expect(System::CPU.count).to be_a(Integer).and be > 0
      expect(System::CPU.usable).to be_a(Integer).and be > 0
      expect(System::CPU.usable).to be <= System::CPU.count
    end
  end
end
