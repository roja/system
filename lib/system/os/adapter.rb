# frozen_string_literal: true

require 'system'

class System
  module OS
    # The platform facts the distribution is read from. The default reads this host; a spec replaces it with one whose
    # answers it chooses, so every path is exercised on every runner.
    #
    # @since 2.1.0
    class Adapter
      # Where a host states its distribution. os-release(5) says the first is the one to read, and the second only
      # where the first does not exist.
      ETC = '/etc/os-release'

      # The fallback path os-release(5) names, read only where {ETC} does not exist.
      USR_LIB = '/usr/lib/os-release'

      # The text of this host's os-release file, or nil where it keeps none.
      #
      # The two paths are never merged: the specification says an application checks for the first and exclusively uses
      # its data if it exists, so a host that has both states one distribution rather than two halves of one. Windows
      # keeps no such file and answers nil without looking for one.
      #
      # @return [String, nil]
      def os_release
        return if System::OS.windows?

        path = [ETC, USR_LIB].find { |candidate| File.exist?(candidate) }

        File.read(path) if path
      rescue SystemCallError
        nil
      end
    end
  end
end
