# frozen_string_literal: true

class System
  module Helpers
    # The cgroup a process is held in, read without asking which resource is being measured.
    #
    # Both hierarchies state the same three things to every reader: `/proc/self/cgroup` names the cgroup this process is
    # in, one line per hierarchy, and a limit or a figure for a resource is written on that cgroup's directory or on one
    # of its parents. Only the line to read and the file to open depend on the controller, so those three parts sit here
    # and the memory and CPU controllers ask them rather than each parsing the same text.
    #
    # @api private
    module Cgroup
      # The cgroup this process is in, from the text of `/proc/self/cgroup`.
      #
      # Version 2 states it on the line with the number `0` and no controller, and version 1 on the line whose
      # comma-separated controllers include the one asked for.
      #
      # @param [String, nil] text The contents of `/proc/self/cgroup`, or nil where the file could not be read.
      # @param [String, nil] controller The controller to find, or nil for the version 2 line.
      # @return [String] the path, or `''` where no line names the controller.
      def path(text, controller:)
        text.to_s.each_line do |line|
          number, controllers, directory = line.strip.split(':', 3)
          next unless directory

          return directory if controller.nil? ? number == '0' : controllers.to_s.split(',').include?(controller)
        end

        ''
      end
      module_function :path

      # Every directory a value can be written in, this process's own cgroup first and the root of the hierarchy last.
      #
      # @param [String] root The directory the hierarchy is mounted at.
      # @param [String] path The cgroup this process is in.
      # @return [Array<String>]
      def directories(root, path)
        parts = path.to_s.split('/').reject(&:empty?)

        parts.length.downto(0).map { |depth| File.join(root, *parts.first(depth)) }
      end
      module_function :directories

      # A file beside the hierarchy, read as it was written.
      #
      # @param [String] directory The cgroup's directory.
      # @param [String] file The file to read.
      # @return [String, nil] nil where the file is absent or unreadable.
      def read(directory, file)
        path = File.join(directory, file)
        File.read(path) if File.exist?(path)
      rescue SystemCallError
        nil
      end
      module_function :read
    end
  end
end
