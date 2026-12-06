require 'system'

class System
  # Information about the environment the current process was given.
  #
  # Every answer comes from `ENV`, so a spec presents another host by setting the variables it wants rather than by
  # standing something in for the platform.
  #
  # @since 0.2.0
  module Environment
    # Get whether the process holds any environment variable, or the one named.
    #
    # @example MRI
    #   System::Environment.exist? # => true
    # @example A host without an environment, such as MRuby
    #   System::Environment.exist? # => false
    # @param [nil, #to_s] name
    # @return [true, false]
    # @since 0.2.0
    def exist?(name = nil)
      return false unless Kernel.const_defined?(:ENV)
      return !ENV.empty? if name.nil?

      ENV.key?(name.to_s.strip)
    end
    module_function :exist?

    # Get the current `PATH` environment variable.
    #
    # @return [nil, String]
    # @since 0.2.0
    def path
      return unless exist?('PATH')

      ENV['PATH']
    end
    module_function :path

    # Get whether the `PATH` environment variable exists.
    #
    # @return [true, false]
    # @since 0.2.0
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
    # @since 0.2.0
    def executable_exists?(command)
      search_path = path
      return false if search_path.nil?

      names = executable_names(command.to_s)

      search_path.split(File::PATH_SEPARATOR).any? do |directory|
        names.any? do |name|
          candidate = File.join(directory, name)
          File.file?(candidate) && File.executable?(candidate)
        end
      end
    end
    module_function :executable_exists?

    # The names a command may be filed under on this host: its own, and on Windows its own with each extension
    # `PATHEXT` lists.
    #
    # @param [String] command
    # @return [<String>]
    # @since 0.2.0
    def executable_names(command)
      return [command] unless System::OS.windows?

      extensions = ENV.fetch('PATHEXT', '.COM;.EXE;.BAT;.CMD').split(';').map(&:downcase)

      [command] + extensions.map { |extension| "#{command}#{extension}" }
    end
    module_function :executable_names
    private_class_method :executable_names
  end

  # Alias for {Environment}.
  #
  # @since 0.2.0
  Env = Environment
end
