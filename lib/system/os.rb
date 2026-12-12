# frozen_string_literal: true

require 'system'

class System
  # Information about the current Operating System (OS) running on the current system.
  #
  # The seven names are Symbols, as they were in 0.1.3, so `System::OS.name == System::OS::OSX` and a case statement
  # over the constants are the tests a caller already has. Which operating system within a family the host runs is
  # {Types}, whose classes compare equal to the Symbol of their own flavour.
  #
  # @since 0.1.1
  module OS
    # Unknown OS
    # @since 0.1.1
    Unknown = :unknown

    # Any OS running the Linux kernel
    # @since 0.1.1
    Linux = :linux

    # Any Windows OS
    # @since 0.1.1
    Windows = :windows

    # Any Solaris OS
    # @since 0.1.1
    Solaris = :solaris

    # Any OS running the BSD kernel. Every BSD answers this name, as 0.1.3 did; {flavour} says which one.
    # @since 0.1.1
    BSD = :bsd

    # Any OSX OS
    # @since 0.1.1
    OSX = :osx

    # Any OS running the Darwin kernel
    # @since 0.1.1
    Darwin = :darwin

    # The operating systems the gem can name, as a hierarchy: `Types::FreeBSD < Types::BSD < Types::UNIX`.
    #
    # A class compares equal to the Symbol of its flavour, so `System::OS.current == System::OS::OSX` holds on a Mac.
    # The comparison does not work the other way round, because `Symbol#==` never asks the class: write
    # `System::OS.name == System::OS::OSX` when the Symbol is on the left.
    #
    # @since 1.0.0
    class Types
      class << self
        # The flavour this type names, as a Symbol: `:osx`, `:freebsd`, `:cygwin`.
        #
        # @return [Symbol]
        def to_sym
          @to_sym ||= to_s.split('::').last.downcase.to_sym
        end

        alias flavour to_sym

        # The Symbol {OS.name} answers for a host of this type, which is the family name where 0.1.3 folded a
        # flavour into one: a FreeBSD host answers `:bsd` and a Cygwin host `:windows`.
        #
        # A host's name cannot change under a process, so the table is read once and every call after it is a read.
        #
        # @return [Symbol]
        def os_name
          @os_name ||= NAMES.fetch(self) { to_sym }
        end

        # A type stands for the host whose Symbol equals its flavour.
        #
        # @param other [Object]
        # @return [true, false]
        def ==(other)
          other == to_sym || super
        end

        # The same, for a `case` statement: a family matches every type below it, and a name matches the type that
        # answers it, so one branch covers every BSD rather than one branch for each flavour.
        #
        # @param other [Class, Symbol]
        # @return [true, false]
        def ===(other)
          candidate = other.is_a?(Module) ? other : Types.list.find { |known| known.to_sym == other }

          return !!(candidate <= self) if candidate.is_a?(Module) && candidate <= Types

          super
        end

        # Every known type, the families included.
        #
        # @return [Array<Class>]
        def list
          ObjectSpace.each_object(Class).select { |klass| klass < self }
        end
      end

      # Any UNIX OS
      # @since 1.0.0
      class UNIX < Types; end

      # Any Linux OS
      # @since 1.0.0
      class Linux < UNIX; end

      # Any Solaris OS
      # @since 1.0.0
      class Solaris < UNIX; end

      # Any AIX OS
      # @since 1.0.0
      class AIX < UNIX; end

      # Any IRIX OS
      # @since 1.0.0
      class IRIX < UNIX; end

      # Any HPUX OS
      # @since 1.0.0
      class HPUX < UNIX; end

      # A Cygwin host is a POSIX layer on a Windows kernel, so it answers the 0.1.3 name `:windows` while
      # {Types.flavour} and {OS.flavour} answer `:cygwin`.
      # @since 1.0.0
      class Cygwin < UNIX; end

      # Any BSD OS
      # @since 1.0.0
      class BSD < UNIX; end

      # Any FreeBSD OS
      # @since 1.0.0
      class FreeBSD < BSD; end

      # Any OpenBSD OS
      # @since 1.0.0
      class OpenBSD < BSD; end

      # Any NetBSD OS
      # @since 1.0.0
      class NetBSD < BSD; end

      # Any DragonFly OS
      # @since 1.0.0
      class DragonFly < BSD; end

      # Any Darwin OS that Apple did not build, whose name 0.1.3 kept apart from OSX
      # @since 1.0.0
      class Darwin < BSD; end

      # Any OSX OS
      # @since 1.0.0
      class OSX < Darwin; end

      # Any Windows OS
      # @since 1.0.0
      class Windows < Types; end

      # Unknown OS
      # @since 1.0.0
      class Unknown < Types; end

      # The name a host of each type answers, where 0.1.3 folded the flavour into a family.
      # @since 1.0.0
      NAMES = {
        BSD => :bsd,
        FreeBSD => :bsd,
        OpenBSD => :bsd,
        NetBSD => :bsd,
        DragonFly => :bsd,
        Cygwin => :windows
      }.freeze
    end

    class << self
      # The types the gem knows, the families included.
      #
      # @return [Array<Class>]
      # @since 1.0.0
      def list
        Types.list
      end

      # The name of the operating system running on this host, as a Symbol, which is what a 0.1.3 caller compares
      # against the constants.
      #
      # @return [Symbol] The name of the operating system.
      # @example Return OS name
      #   System::OS.name # => :osx
      # @example Assert current OS
      #   System::OS.name == System::OS::OSX # => true
      # @since 0.1.1
      def name
        current.os_name
      end

      # The operating system within its family, where 0.1.3's name answers the family: `:freebsd` on a host it named
      # `:bsd`, and `:cygwin` on a host it named `:windows`.
      #
      # @return [Symbol]
      # @example On a FreeBSD host
      #   [System::OS.name, System::OS.flavour] # => [:bsd, :freebsd]
      # @since 1.0.0
      def flavour
        current.flavour
      end

      # The type of the operating system running on this host.
      #
      # The operating system a running process runs on cannot change, so the first answer is kept for the life of the
      # process, as {CPU.count}'s is: every call after it is a lookup rather than the two build-configuration reads and
      # the regex chain {detect} walks. {detect} itself reads nothing of its own, so a caller holding a platform string
      # still asks it directly.
      #
      # @return [Class] a subclass of {Types}
      # @example
      #   System::OS.current == System::OS::OSX # => true on a Mac
      # @since 1.0.0
      def current
        @current ||= detect
      end

      # The type a platform string describes. {current} reads this host's own strings and passes them here, so every
      # row of the table can be asserted on any runner.
      #
      # @param platform [String, nil] what the interpreter calls the platform, `RUBY_PLATFORM`.
      # @param host_os [String, nil] what the build configuration calls the host system.
      # @param build_vendor [String, nil] the vendor the interpreter was built for, which separates OSX from Darwin.
      # @return [Class] a subclass of {Types}
      # @since 1.0.0
      def detect(platform: System::Ruby.platform, host_os: configured('host_os'),
                 build_vendor: configured('build_vendor'))
        # 0.1.3 asked the build configuration first and fell back to the platform, which is the order that answers on
        # JRuby, whose platform is the string "java".
        jvm = platform == 'java'

        [host_os, platform].each do |candidate|
          type = match(candidate, build_vendor, jvm)
          return type if type
        end

        Types::Unknown
      end

      # Get if the host OS is derived from UNIX. Unlike the name predicates this asks about the hierarchy rather
      # than the name, so every Linux, Solaris and BSD host answers true.
      #
      # @return [true, false]
      # @example On Linux
      #   System::OS.unix? # => true
      # @example On Windows
      #   System::OS.unix? # => false
      # @since 1.0.0
      def unix?
        !!(current <= Types::UNIX)
      end

      # @method unknown?
      # Get if the name of the operating system is `System::OS::Unknown`.
      #
      # @since 0.1.3
      # @return [true, false]

      # @method linux?
      # Get if the name of the operating system is `System::OS::Linux`.
      #
      # @since 0.1.3
      # @return [true, false]
      # @example
      #   System::OS.name # => :linux
      #   System::OS.linux? # => true

      # @method windows?
      # Get if the name of the operating system is `System::OS::Windows`. A Cygwin host answers true, as it did in
      # 0.1.3; ask {cygwin?} for the flavour.
      #
      # @since 0.1.3
      # @return [true, false]
      # @example
      #   System::OS.name # => :windows
      #   System::OS.windows? # => true

      # @method solaris?
      # Get if the name of the operating system is `System::OS::Solaris`.
      #
      # @since 0.1.3
      # @return [true, false]

      # @method bsd?
      # Get if the name of the operating system is `System::OS::BSD`, which every BSD answers.
      #
      # @since 0.1.3
      # @return [true, false]
      # @example On FreeBSD
      #   System::OS.name # => :bsd
      #   System::OS.bsd? # => true

      # @method osx?
      # Get if the name of the operating system is `System::OS::OSX`.
      #
      # @since 0.1.3
      # @return [true, false]

      # @method darwin?
      # Get if the name of the operating system is `System::OS::Darwin`, which an Apple build does not answer: it
      # answers `:osx`.
      #
      # @since 0.1.3
      # @return [true, false]

      # @method freebsd?
      # Get if the host runs the flavour `:freebsd`, whose name is `:bsd`.
      #
      # @since 1.0.0
      # @return [true, false]

      # @method openbsd?
      # Get if the host runs the flavour `:openbsd`, whose name is `:bsd`.
      #
      # @since 1.0.0
      # @return [true, false]

      # @method netbsd?
      # Get if the host runs the flavour `:netbsd`, whose name is `:bsd`.
      #
      # @since 1.0.0
      # @return [true, false]

      # @method dragonfly?
      # Get if the host runs the flavour `:dragonfly`, whose name is `:bsd`.
      #
      # @since 1.0.0
      # @return [true, false]

      # @method cygwin?
      # Get if the host runs the flavour `:cygwin`, whose name is `:windows`.
      #
      # @since 1.0.0
      # @return [true, false]

      # @method aix?
      # Get if the host runs the flavour `:aix`.
      #
      # @since 1.0.0
      # @return [true, false]

      # @method irix?
      # Get if the host runs the flavour `:irix`.
      #
      # @since 1.0.0
      # @return [true, false]

      # @method hpux?
      # Get if the host runs the flavour `:hpux`.
      #
      # @since 1.0.0
      # @return [true, false]

      # Every name 0.1.3 documented answers true only for the host that has it.
      [Unknown, Linux, Windows, Solaris, BSD, OSX, Darwin].each do |os|
        define_method("#{os}?") { name == os }
      end

      # The flavours below a name, so a caller can tell one BSD from another.
      %i[freebsd openbsd netbsd dragonfly cygwin aix irix hpux].each do |os|
        define_method("#{os}?") { flavour == os }
      end

      private

      # What the build configuration says, on an interpreter that has one.
      #
      # @return [String, nil]
      def configured(key)
        defined?(RbConfig::CONFIG) ? RbConfig::CONFIG[key] : nil
      end

      # The type one platform string describes, or nil when it describes none this gem knows.
      #
      # @param os_name [String, nil]
      # @param build_vendor [String, nil]
      # @param jvm [true, false] whether the interpreter runs on a JVM, whose build configuration names no vendor
      # @return [Class, nil]
      def match(os_name, build_vendor, jvm)
        return nil if os_name.nil?

        case os_name
        when /cygwin/i then Types::Cygwin
        when /dragonfly/i then Types::DragonFly
        when /freebsd/i then Types::FreeBSD
        when /openbsd/i then Types::OpenBSD
        when /netbsd/i then Types::NetBSD
        when /aix/i then Types::AIX
        when /irix/i then Types::IRIX
        when /hp-?ux/i then Types::HPUX
        when /solaris|sunos/i then Types::Solaris
        # Apple's Darwin is OSX, and anyone else's is a kernel without the rest of the system on top of it. A JVM's
        # build configuration names no vendor, so a Mac on JRuby read as that bare kernel and answered :darwin where
        # 0.1.3 answered :osx; on a JVM the host is the machine it runs on, and macOS is the only system that reports
        # darwin there.
        when /darwin/i then mac?(build_vendor, jvm) ? Types::OSX : Types::Darwin
        when /mac.*os.*x/i then Types::OSX
        # Ruby names a Windows build `x64-mingw-ucrt` or `x64-mswin64_140`, neither of which holds "win", so the
        # build's own names are matched too. "win" alone stays below darwin, which holds it as a substring.
        when /win|mingw|mswin/i then Types::Windows
        when /linux|android/i then Types::Linux
        # A BSD without a flavour in its string, which is what a bare kernel build reports.
        when /bsd/i then Types::BSD
        end
      end

      # Whether a `darwin` host is Apple's macOS. The build configuration says so where it names a vendor, and a JVM
      # names none at all: nil where its configuration holds no entry, and the empty string where the entry is there and
      # states nothing. Both spellings name no vendor, so both are read as one, rather than leaving a Mac on the second
      # of them a bare kernel.
      #
      # @param build_vendor [String, nil]
      # @param jvm [true, false]
      # @return [true, false]
      def mac?(build_vendor, jvm)
        build_vendor == 'apple' || (jvm && build_vendor.to_s.empty?)
      end
    end
  end
end
