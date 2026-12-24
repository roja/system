# frozen_string_literal: true

require 'spec_helper'

# Callers start with `System::OS.name` and then ask one of the name predicates, so the namespace has to answer as it did
# in 0.1.3 while the hierarchy below it names the flavour.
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

    # The platform a process runs on cannot change under it, so what every call after the first costs is a lookup
    # rather than the two build-configuration reads and the regex chain `.detect` walks. `CPU.count` keeps its answer
    # the same way, and it is proved the same way: the source is made to fail and the answer still comes back. `.detect`
    # stays pure, which is what lets a platform string be asserted on any runner.
    it 'answers from memory after the first call, so the platform is not read again' do
      first = described_class.current

      expect(described_class.detect(:platform => 'x86_64-linux', :host_os => 'linux-gnu'))
        .to eq(System::OS::Types::Linux)

      allow(described_class).to receive(:detect).and_raise('the platform was read a second time')

      expect(described_class.current).to be(first)
    end

    # `.current` keeps its answer the same way one level up, and the name table is proved the same way: it is made to
    # fail and the answer still comes back. A host's name cannot change under a process either, so what every call
    # after the first costs is a read rather than a lookup in the table.
    it 'answers the name from memory after the first call, so the table is not read again' do
      type = described_class.current.class
      type.remove_instance_variable(:@os_name) if type.instance_variable_defined?(:@os_name)
      first = described_class.name

      stub_const('System::OS::Types::NAMES', Class.new(Hash) { def fetch(*) = raise 'the table was read again' }.new)

      expect(described_class.name).to eq(first)
    end
  end

  describe '.unix?' do
    # A caller writes `if System::OS.unix?` and, where it serialises the answer, `== false`; nil breaks both.
    it 'answers true or false, never nil' do
      expect(described_class.unix?).to be(true).or be(false)
    end
  end

  # Every type the gem knows, presented as the host, with the name it answers, the flavour below it and the predicates
  # that hold. The table is written out rather than derived from the code, so a predicate that drifts from its
  # documented meaning fails here.
  hosts = {
    System::OS::Types::Linux => [:linux, :linux, %i[linux unix]],
    System::OS::Types::OSX => [:osx, :osx, %i[osx unix]],
    System::OS::Types::Darwin => [:darwin, :darwin, %i[darwin unix]],
    System::OS::Types::FreeBSD => [:bsd, :freebsd, %i[bsd freebsd unix]],
    System::OS::Types::OpenBSD => [:bsd, :openbsd, %i[bsd openbsd unix]],
    System::OS::Types::NetBSD => [:bsd, :netbsd, %i[bsd netbsd unix]],
    System::OS::Types::DragonFly => [:bsd, :dragonfly, %i[bsd dragonfly unix]],
    System::OS::Types::Cygwin => [:windows, :cygwin, %i[windows cygwin unix]],
    System::OS::Types::Solaris => [:solaris, :solaris, %i[solaris unix]],
    System::OS::Types::AIX => [:aix, :aix, %i[aix unix]],
    System::OS::Types::IRIX => [:irix, :irix, %i[irix unix]],
    System::OS::Types::HPUX => [:hpux, :hpux, %i[hpux unix]],
    System::OS::Types::Windows => [:windows, :windows, %i[windows]],
    System::OS::Types::Unknown => [:unknown, :unknown, %i[unknown]]
  }.freeze

  predicates = %i[unknown linux windows solaris bsd osx darwin freebsd openbsd netbsd dragonfly cygwin aix irix
                  hpux unix].freeze

  describe 'each type the gem knows' do
    hosts.each do |type, (name, flavour, holds)|
      it "names #{type} #{name.inspect}, flavours it #{flavour.inspect} and answers #{holds.join(', ')}" do
        allow(described_class).to receive(:current).and_return(type)

        expect(described_class.name).to eq(name)
        expect(described_class.flavour).to eq(flavour)
        expect(predicates.select { |predicate| described_class.public_send("#{predicate}?") }).to eq(holds)
      end
    end
  end

  describe 'the types themselves' do
    # The two idioms a caller has: the name against a constant, and the current type against one.
    it 'compares equal to the Symbol of its own flavour, and to no other' do
      expect(System::OS::Types::OSX == :osx).to be(true)
      expect(System::OS::Types::FreeBSD == :bsd).to be(false)
    end

    it 'matches in a case statement whose subject is a type' do
      answer = case System::OS::Types::FreeBSD
               when System::OS::Types::OSX then :osx
               when System::OS::Types::FreeBSD then :freebsd
               end

      expect(answer).to eq(:freebsd)
    end

    # A case over the hierarchy is what the classes are for: one branch for every BSD rather than one for each
    # flavour, with the same branch matching a type and the name that type answers.
    it 'matches a family for every type below it, and for the name that type answers' do
      by_type = [System::OS::Types::FreeBSD, System::OS::Types::OSX, System::OS::Types::Linux].map do |type|
        case type
        when System::OS::Types::BSD then :bsd
        when System::OS::Types::UNIX then :unix
        else :none
        end
      end

      by_name = %i[freebsd osx linux].map do |name|
        case name
        when System::OS::Types::BSD then :bsd
        when System::OS::Types::UNIX then :unix
        else :none
        end
      end

      expect(by_type).to eq(%i[bsd bsd unix])
      expect(by_name).to eq(%i[bsd bsd unix])
    end

    it 'keeps the 0.1.3 hierarchy' do
      expect(System::OS::Types::FreeBSD.ancestors).to include(System::OS::Types::BSD, System::OS::Types::UNIX)
      expect(System::OS::Types::Windows.ancestors).not_to include(System::OS::Types::UNIX)
    end

    # The classes are the hierarchy, not modules a caller reads a name off, so they keep Module#name intact for error
    # reporters and serialisers.
    it 'keeps Module#name a String' do
      expect([System::OS::Types::FreeBSD, System::OS::Types::UNIX].map(&:name))
        .to eq(%w[System::OS::Types::FreeBSD System::OS::Types::UNIX])
    end
  end

  describe '.detect' do
    # A platform string the gem does not know is answered rather than guessed at, which is what makes the ladder
    # safe to extend.
    it 'answers Unknown when neither string names a system the gem knows' do
      detected = described_class.detect(:platform => 'java', :host_os => nil, :build_vendor => nil)

      expect(detected).to eq(System::OS::Types::Unknown)
    end

    # Three systems are named by a string that carries neither the word their family is usually spelled with nor the
    # flavour the family is narrowed to: a bare kernel build with no flavour in its target, an Android build whose
    # target does not say linux, and Mac OS X written out rather than named darwin. Each has a line of its own in the
    # chain, so each example is the only one that fails when that line goes.
    it 'answers BSD for a bare kernel build, whose target names no flavour' do
      detected = described_class.detect(:platform => 'x86_64-unknown-bsd', :host_os => nil, :build_vendor => nil)

      expect(detected).to eq(System::OS::Types::BSD)
    end

    it 'answers Linux for an Android build, whose target need not say linux' do
      detected = described_class.detect(:platform => 'aarch64-android', :host_os => nil, :build_vendor => nil)

      expect(detected).to eq(System::OS::Types::Linux)
    end

    it 'answers OSX for a string that writes Mac OS X out instead of naming darwin' do
      detected = described_class.detect(:platform => 'mac os x', :host_os => nil, :build_vendor => nil)

      expect(detected).to eq(System::OS::Types::OSX)
    end
  end

  describe '.list' do
    it 'names every type, the families included' do
      types = [System::OS::Types::FreeBSD, System::OS::Types::UNIX, System::OS::Types::Windows]

      expect(described_class.list).to include(*types)
    end
  end

  # The distribution is read from an os-release file, and these examples present a host by handing that file's text to
  # an adapter, so every answer is asserted on every runner. The real files are captured beside them, so the parse is
  # held against a distribution's own file rather than one this suite wrote.
  describe 'the distribution' do
    def fixture(name)
      Pathname.new(__dir__).join('..', 'fixtures', 'os', name).read
    end

    # A host that answers the text it is handed, so every distribution is asserted on every runner.
    def present(text)
      adapter = OsReleaseFixtureAdapter.new(text)
      described_class.adapter = adapter
      adapter
    end

    after { described_class.adapter = System::OS::Adapter.new }

    it 'answers the distribution os-release names' do
      {
        'os_release_ubuntu.txt' => :ubuntu,
        'os_release_rocky.txt' => :rocky,
        'os_release_alpine.txt' => :alpine,
        'os_release_arch.txt' => :arch
      }.each do |name, distribution|
        present(fixture(name))

        expect(described_class.distribution).to eq(distribution)
      end
    end

    it 'answers the families ID_LIKE names, closest first' do
      {
        'os_release_ubuntu.txt' => [:debian],
        'os_release_rocky.txt' => %i[rhel centos fedora],
        'os_release_alpine.txt' => [],
        'os_release_arch.txt' => []
      }.each do |name, families|
        present(fixture(name))

        expect(described_class.distribution_like).to eq(families)
      end
    end

    it 'answers like? for the distribution and each family it names' do
      present(fixture('os_release_rocky.txt'))

      expect(described_class.like?(:rhel)).to be(true)
      expect(described_class.like?('fedora')).to be(true)
      expect(described_class.like?(:rocky)).to be(true)
      expect(described_class.like?(:debian)).to be(false)
    end

    # The quoting fixture is one this suite wrote rather than a capture: the three shapes a value takes, the escapes a
    # double-quoted value allows, a comment after an unquoted value, and a line that is none of those.
    it 'reads quoted values as the shell would, without expanding them' do
      present(fixture('os_release_quoting.txt'))

      expect(described_class.distribution).to eq(:'my-distro')
      expect(described_class.distribution_like).to eq(%i[debian ubuntu])

      written = System::Helpers::OsRelease.parse(fixture('os_release_quoting.txt'))

      expect(written).not_to have_key('BROKEN LINE')
      expect(written['NAME']).to eq('Say "hi" $HOME')
      expect(written['VERSION_ID']).to eq('1.0')
    end

    # os-release(5) says to check /etc/os-release and exclusively use its data if it exists, so a host keeping both
    # reads one file rather than a merge of the two.
    it 'reads /usr/lib/os-release only where /etc/os-release is absent, and never both' do
      adapter = described_class::Adapter.new

      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:read).and_call_original
      # Both paths say they are there, and the fallback is the only one on a host without the first, so the example
      # asserts one file read rather than what this runner happens to keep.
      # The adapter answers nil without looking for a file on a Windows host, whose paths are not these, so the example
      # presents a host whose reads reach the two paths this example stubs.
      allow(described_class).to receive(:windows?).and_return(false)
      allow(File).to receive(:exist?).with(described_class::Adapter::USR_LIB).and_return(true)
      allow(File).to receive(:exist?).with(described_class::Adapter::ETC).and_return(false)
      allow(File).to receive(:read).with(described_class::Adapter::USR_LIB).and_return("ID=alpine\n")
      allow(File).to receive(:read).with(described_class::Adapter::ETC).and_return("ID=ubuntu\n")

      expect(adapter.os_release).to eq("ID=alpine\n")
      expect(File).not_to have_received(:read).with(described_class::Adapter::ETC)

      allow(File).to receive(:exist?).with(described_class::Adapter::ETC).and_return(true)

      expect(adapter.os_release).to eq("ID=ubuntu\n")
    end

    it 'answers no distribution where the host keeps no os-release' do
      present(nil)

      expect(described_class.distribution).to be_nil
      expect(described_class.distribution_like).to eq([])
      expect(described_class.like?(:ubuntu)).to be(false)
    end

    it 'answers no distribution for a file with no ID' do
      present("NAME=Thing\n")

      expect(described_class.distribution).to be_nil
    end

    # The file does not change while a process runs, so the three readers share one read of it.
    it 'reads the file once' do
      adapter = present(fixture('os_release_ubuntu.txt'))

      described_class.distribution
      described_class.distribution_like
      described_class.like?(:debian)

      expect(adapter.asked).to eq(1)
    end
  end

  # The product version is the one people mean when they name a release, and each platform states it in its own place:
  # the os-release file on Linux and FreeBSD, `sw_vers` on a Mac and the Windows operating system class. A host is
  # presented by handing the adapter its platform's answer, so every path is asserted on every runner.
  describe '.version' do
    def fixture(name)
      Pathname.new(__dir__).join('..', 'fixtures', 'os', name).read
    end

    # A host of one type whose adapter answers what the example chooses for its platform.
    def present(type, answers)
      adapter = HostVersionAdapter.new(answers)
      described_class.adapter = adapter
      allow(described_class).to receive(:current).and_return(type)
      adapter
    end

    after do
      described_class.adapter = System::OS::Adapter.new
      allow(described_class).to receive(:current).and_call_original
    end

    it 'answers the version os-release states' do
      {
        'os_release_ubuntu.txt' => '24.04',
        'os_release_rocky.txt' => '9.5',
        'os_release_alpine.txt' => '3.21.0'
      }.each do |name, version|
        present(System::OS::Types::Linux, :os_release => fixture(name))

        expect(described_class.version).to eq(version)
      end
    end

    it 'answers nil where os-release states no VERSION_ID' do
      present(System::OS::Types::Linux, :os_release => fixture('os_release_arch.txt'))

      expect(described_class.version).to be_nil
    end

    it 'answers the product version sw_vers prints on a Mac' do
      present(System::OS::Types::OSX, :sw_vers => "15.2\n")

      expect(described_class.version).to eq('15.2')
    end

    it 'answers nil where sw_vers states no version' do
      present(System::OS::Types::OSX, :sw_vers => nil)

      expect(described_class.version).to be_nil
    end

    it 'answers the version Windows states' do
      present(System::OS::Types::Windows, :windows_version => "10.0.26100\r\n")

      expect(described_class.version).to eq('10.0.26100')
    end

    it 'answers nil where Windows states an empty version' do
      present(System::OS::Types::Windows, :windows_version => '')

      expect(described_class.version).to be_nil
    end

    # Solaris keeps no source of its own, so the answer is nil and no child is started for one.
    it 'answers no version on a platform that states none' do
      adapter = present(System::OS::Types::Solaris, {})

      expect(described_class.version).to be_nil
      expect(adapter.asked).to be_empty
    end

    # The version changes only with an upgrade or a reboot, so the tool that states it runs once.
    it 'answers from memory after the first call' do
      adapter = present(System::OS::Types::OSX, :sw_vers => "15.2\n")

      described_class.version
      described_class.version

      expect(adapter.asked).to eq([:sw_vers])
    end
  end
end
