# frozen_string_literal: true

require 'system'

class System
  # Information about the environment the current process was given.
  #
  # Every answer comes from `ENV`, so a spec presents another host by setting the variables it wants rather than by
  # standing something in for the platform.
  #
  # @since 1.0.0
  module Environment
    # Get whether the process holds any environment variable, or the one named.
    #
    # @example MRI
    #   System::Environment.exist? # => true
    # @example A process where ENV is not defined at all
    #   System::Environment.exist? # => false
    # @param [nil, #to_s] name
    # @return [true, false]
    # @since 1.0.0
    def exist?(name = nil)
      return false unless defined?(ENV)
      return !ENV.empty? if name.nil?

      !variable(name).nil?
    end
    module_function :exist?

    # Get the current `PATH` environment variable.
    #
    # @return [nil, String]
    # @since 1.0.0
    def path
      variable('PATH')
    end
    module_function :path

    # Get the language this process's locale names, as an ISO 639-1 code.
    #
    # A locale name is `language[_territory][.codeset][@modifier]`, so the leading component is the language and the
    # territory, the codeset and the modifier say nothing about it: `de_DE.UTF-8` answers `:de` and `pt_BR` answers
    # `:pt`. The variables are read in the order POSIX gives them, `LC_ALL`, then `LC_MESSAGES`, then `LANG`, and one
    # held empty is read past, which is how POSIX reads an empty `LC_ALL` and what an image that exports `LANG=` for a
    # child leaves behind.
    #
    # `C` and `POSIX` name a locale and no language, so they answer nothing, and so does a component {LANGUAGES} does
    # not hold: the nearest code this table carries would be a guess about a language the standard does not name.
    #
    # @example A German locale
    #   System::Environment.language # => :de
    # @example The C locale, which names no language
    #   System::Environment.language # => nil
    # @return [nil, Symbol] the language's ISO 639-1 code, or nil where the locale names no language.
    # @since 2.0.0
    def language
      value = locale
      return if value.nil?

      code = value.split(/[_.@]/, 2).first.to_sym

      code if LANGUAGES.include?(code)
    end
    module_function :language

    # The two-letter codes ISO 639-1 assigns, which is the set a locale's language component is answered from: a
    # component outside it names no language the standard holds, where the nearest code in it would be this library's
    # guess rather than the locale's fact.
    #
    # @since 2.0.0
    LANGUAGES = %i[
      aa ab ae af ak am an ar as av ay az ba be bg
      bh bi bm bn bo br bs ca ce ch co cr cs cu cv
      cy da de dv dz ee el en eo es et eu fa ff fi
      fj fo fr fy ga gd gl gn gu gv ha he hi ho hr
      ht hu hy hz ia id ie ig ii ik io is it iu ja
      jv ka kg ki kj kk kl km kn ko kr ks ku kv kw
      ky la lb lg li ln lo lt lu lv mg mh mi mk ml
      mn mr ms mt my na nb nd ne ng nl nn no nr nv
      ny oc oj om or os pa pi pl ps pt qu rm rn ro
      ru rw sa sc sd se sg si sk sl sm sn so sq sr
      ss st su sv sw ta te tg th ti tk tl tn to tr
      ts tt tw ty ug uk ur uz ve vi vo wa wo xh yi
      yo za zh zu
    ].freeze

    # Get the locale variable that decides the language, in the order POSIX gives them.
    #
    # @return [nil, String] nil where the process holds no locale variable, or holds each of them empty.
    # @since 2.0.0
    def locale
      %w[LC_ALL LC_MESSAGES LANG].each do |name|
        value = variable(name)
        return value unless value.nil? || value.empty?
      end

      nil
    end
    module_function :locale
    private_class_method :locale

    # Get what the process holds for a variable, whatever case the host keeps its name in.
    #
    # Windows holds a variable's name in either case and sets the search path as `Path`, and an interpreter that does
    # not normalise the names answers nothing for `PATH` there: a JVM on Windows answered no search path at all, so
    # every executable was missing from it. A name is looked up as written first, so no host that answers today
    # changes its answer.
    #
    # @param [#to_s] name
    # @return [nil, String] nil when the process holds no such variable.
    # @since 1.0.0
    def variable(name)
      wanted = name.to_s.strip

      # A process with no environment at all holds no variable, and reading one there raises rather than answering: the
      # three answers built on this one hold up their end of what `exist?` states by answering nothing.
      return unless defined?(ENV)
      return ENV[wanted] if ENV.key?(wanted)
      return unless System::OS.windows?

      held = ENV.keys.find { |key| key.casecmp?(wanted) }
      held && ENV.fetch(held, nil)
    end
    module_function :variable
    private_class_method :variable

    # Get whether the `PATH` environment variable exists.
    #
    # @return [true, false]
    # @since 1.0.0
    def path?
      !path.nil?
    end
    module_function :path?

    # Get whether an executable exists by searching for it in the system `PATH` environment variable.
    #
    # Windows finds an executable by its extension, so there the command is also tried with each extension the
    # platform lists in `PATHEXT`.
    #
    # An interpreter that carries no `File.executable?` cannot tell a program from a file that is only readable, and
    # an embedded build is that interpreter: answering false there would say the command is missing from a search path
    # it may well be on, so the answer is nil and a caller knows the host did not state it.
    #
    # @param [#to_s] command
    # @return [true, false, nil] nil where the interpreter cannot tell a program from a file.
    # @since 1.0.0
    def executable_exists?(command)
      return unless executable_check?

      name = command.to_s

      # A shell searches the path only for a name with no separator in it, and a name with one is the file the caller
      # means: an absolute path never lived on the search path, so joining it onto every directory found nothing.
      # Windows writes that separator as a backslash, which is `File::ALT_SEPARATOR` there rather than
      # `File::SEPARATOR`, so a name such as `C:\tools\ruby.exe` is the same file to check and not a name to search.
      return executable_file?(name) if separator?(name)

      search_path = path
      return false if search_path.nil?

      names = executable_names(name)

      # An empty entry on the search path is the current directory, which is how `PATH=:/usr/bin` is read.
      search_path.split(File::PATH_SEPARATOR, -1).any? do |directory|
        directory = '.' if directory.empty?
        names.any? { |candidate| executable_file?(File.join(directory, candidate)) }
      end
    end
    module_function :executable_exists?

    # The names a command may be filed under on this host: its own, and on Windows its own with each extension
    # `PATHEXT` lists.
    #
    # @param [String] command
    # @return [<String>]
    # @since 1.0.0
    def executable_names(command)
      return [command] unless System::OS.windows?

      extensions = (variable('PATHEXT') || '.COM;.EXE;.BAT;.CMD').split(';').map(&:downcase)

      [command] + extensions.map { |extension| "#{command}#{extension}" }
    end
    module_function :executable_names
    private_class_method :executable_names

    # Whether a command names a file rather than a program the search path holds: one separator is enough, and Windows
    # has two.
    #
    # @param [String] command
    # @return [true, false]
    # @since 1.0.0
    def separator?(command)
      [File::SEPARATOR, File::ALT_SEPARATOR].compact.any? { |separator| command.include?(separator) }
    end
    module_function :separator?
    private_class_method :separator?

    # Whether this interpreter can tell a program from a file that is only readable.
    #
    # An embedded build carries no `File.executable?`, so asking it raises. `defined?` is no test for that there: the
    # same interpreter answers nil for `File.file?`, which it does have, so a guard built on `defined?` reports an
    # absence that is not one.
    #
    # @return [true, false]
    # @since 2.0.0
    def executable_check?
      File.executable?('/')
      true
    rescue NoMethodError
      false
    end
    module_function :executable_check?
    private_class_method :executable_check?

    # Whether one named file is a program this process may run.
    #
    # @param [String] path
    # @return [true, false]
    # @since 1.0.0
    def executable_file?(path)
      File.file?(path) && File.executable?(path)
    end
    module_function :executable_file?
    private_class_method :executable_file?
  end

  # Alias for {Environment}.
  #
  # @since 1.0.0
  Env = Environment
end
