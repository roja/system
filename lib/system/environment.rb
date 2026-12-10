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
      return false unless Kernel.const_defined?(:ENV)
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
      return unless Kernel.const_defined?(:ENV)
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
    # @param [#to_s] command
    # @return [true, false]
    # @since 1.0.0
    def executable_exists?(command)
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
