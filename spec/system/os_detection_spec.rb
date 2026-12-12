# frozen_string_literal: true

require 'spec_helper'

# OS detection is the one function the dependent gems call, and the ladder that answers it can only be checked on the
# host the suite happens to run on unless the platform strings are injected. Every row below is a pair of strings a
# host really reports, so the whole ladder is asserted on every runner.
#
# A row: the strings the host reports, the type it must answer, the name 0.1.3 callers compare it with, the flavour the
# name folds together, and whether the host is derived from UNIX.
HOSTS = [
  { 'platform' => 'x86_64-linux', :type => System::OS::Types::Linux, :name => :linux, :flavour => :linux,
    :unix => true },
  { 'platform' => 'x86_64-linux-musl', :type => System::OS::Types::Linux, :name => :linux, :flavour => :linux,
    :unix => true },
  { 'platform' => 'aarch64-linux-android', :type => System::OS::Types::Linux, :name => :linux, :flavour => :linux,
    :unix => true },
  { 'platform' => 'arm64-darwin25', :type => System::OS::Types::OSX, :name => :osx, :flavour => :osx, :unix => true,
    'host_os' => 'darwin25', 'build_vendor' => 'apple' },
  { 'platform' => 'arm64-darwin25', :type => System::OS::Types::Darwin, :name => :darwin, :flavour => :darwin,
    :unix => true, 'host_os' => 'darwin25' },
  { 'platform' => 'universal.arm64e-darwin25', :type => System::OS::Types::OSX, :name => :osx, :flavour => :osx,
    :unix => true, 'host_os' => 'darwin25', 'build_vendor' => 'apple' },
  { 'platform' => 'x64-mingw-ucrt', :type => System::OS::Types::Windows, :name => :windows, :flavour => :windows,
    :unix => false },
  { 'platform' => 'x64-mingw32', :type => System::OS::Types::Windows, :name => :windows, :flavour => :windows,
    :unix => false },
  { 'platform' => 'x64-mswin64_140', :type => System::OS::Types::Windows, :name => :windows, :flavour => :windows,
    :unix => false },
  { 'platform' => 'i386-cygwin', :type => System::OS::Types::Cygwin, :name => :windows, :flavour => :cygwin,
    :unix => true, 'host_os' => 'cygwin' },
  { 'platform' => 'amd64-freebsd14', :type => System::OS::Types::FreeBSD, :name => :bsd, :flavour => :freebsd,
    :unix => true },
  { 'platform' => 'x86_64-openbsd7.5', :type => System::OS::Types::OpenBSD, :name => :bsd, :flavour => :openbsd,
    :unix => true, 'host_os' => 'openbsd7.5' },
  { 'platform' => 'x86_64-netbsd', :type => System::OS::Types::NetBSD, :name => :bsd, :flavour => :netbsd,
    :unix => true },
  { 'platform' => 'x86_64-dragonfly', :type => System::OS::Types::DragonFly, :name => :bsd, :flavour => :dragonfly,
    :unix => true },
  { 'platform' => 'x86_64-solaris2.11', :type => System::OS::Types::Solaris, :name => :solaris, :flavour => :solaris,
    :unix => true },
  { 'platform' => 'powerpc-aix', :type => System::OS::Types::AIX, :name => :aix, :flavour => :aix, :unix => true },
  { 'platform' => 'mips-irix6.5', :type => System::OS::Types::IRIX, :name => :irix, :flavour => :irix, :unix => true },
  { 'platform' => 'hppa2.0w-hpux11.11', :type => System::OS::Types::HPUX, :name => :hpux, :flavour => :hpux,
    :unix => true },
  { 'platform' => 'java', :type => System::OS::Types::Linux, :name => :linux, :flavour => :linux, :unix => true,
    'host_os' => 'linux-gnu' },
  # A Mac on a JVM is the pair the JRuby macOS job prints: platform `java`, host `darwin`, and no build vendor at all,
  # which is why the vendor is the row above the platform there. The second row is the same host with a vendor named,
  # which is still OSX; a vendor that is not Apple's would type as the bare kernel, and no row states that because no
  # host reports the pair.
  { 'platform' => 'java', :type => System::OS::Types::OSX, :name => :osx, :flavour => :osx, :unix => true,
    'host_os' => 'darwin' },
  { 'platform' => 'java', :type => System::OS::Types::OSX, :name => :osx, :flavour => :osx, :unix => true,
    'host_os' => 'darwin', 'build_vendor' => 'apple' },
  # A vendor stated as empty names no vendor, and a JVM that states one is a Mac the same as it is with none: the row
  # above, written the other way round. 0.1.3 asked a JVM for `System.getProperty('os.name')`, read `Mac OS X` and
  # answered `:osx`, so a build configuration that spells its vendor as `""` and leaves the Mac a bare kernel loses that
  # answer while looking exactly like one that states nothing.
  { 'platform' => 'java', :type => System::OS::Types::OSX, :name => :osx, :flavour => :osx, :unix => true,
    'host_os' => 'darwin', 'build_vendor' => '' },
  # The same empty vendor off a JVM is the bare kernel, which is what the rows above state for a full interpreter: the
  # blank rule belongs to the interpreter the host is the machine it runs on, not to the vendor string by itself.
  { 'platform' => 'arm64-darwin25', :type => System::OS::Types::Darwin, :name => :darwin, :flavour => :darwin,
    :unix => true, 'host_os' => 'darwin25', 'build_vendor' => '' },
  { 'platform' => 'x86_64-unknown', :type => System::OS::Types::Solaris, :name => :solaris, :flavour => :solaris, :unix => true, 'host_os' => 'sunos5.11' }
].freeze

RSpec.describe 'the platform string to operating system table' do
  HOSTS.each do |row|
    it "reads #{row['platform'].inspect} as #{row[:type]}, named #{row[:name].inspect}, flavour #{row[:flavour]}" do
      detected = System::OS.detect(:platform => row['platform'], :host_os => row['host_os'],
                                   :build_vendor => row['build_vendor'])

      expect(detected).to eq(row[:type])
      expect([detected.os_name, detected.flavour]).to eq([row[:name], row[:flavour]])
    end

    # The same row read the way a caller reads it, with the detected type presented as the host. `unix?` asks the
    # hierarchy rather than the name, which is why a Cygwin host answers true to it and `:windows` to the name.
    it "presents #{row['platform'].inspect} as the host: #{row[:name].inspect}, unix? #{row[:unix]}" do
      detected = System::OS.detect(:platform => row['platform'], :host_os => row['host_os'],
                                   :build_vendor => row['build_vendor'])
      allow(System::OS).to receive(:current).and_return(detected)

      expect([System::OS.name, System::OS.flavour, System::OS.unix?])
        .to eq([row[:name], row[:flavour], row[:unix]])
    end
  end

  # The build configuration is asked first and the platform is the fallback, which is the order 0.1.3 used. Where the
  # two disagree the build configuration wins, and the precedence is written down here rather than left to chance.
  it 'answers from the build configuration where the two strings disagree' do
    expect(System::OS.detect(:platform => 'x86_64-linux', :host_os => 'darwin25', :build_vendor => 'apple'))
      .to eq(System::OS::Types::OSX)
  end

  it 'answers Unknown for a string that names nothing it knows' do
    expect(System::OS.detect(:platform => 'unknown-cpu-unknown-os', :host_os => nil, :build_vendor => nil))
      .to eq(System::OS::Types::Unknown)
  end
end
