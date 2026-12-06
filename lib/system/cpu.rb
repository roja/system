require 'system'

class System

  # Information about the current CPU(s) running on the current system.
  #
  # @since 0.1.1
  class CPU
    class << self

      # The CPU count of the system, including individual CPU cores.
      #
      # @return [Integer] Count of CPU cores.
      # @since 0.1.1
      def count
        return Java::Java.lang.Runtime.getRuntime.availableProcessors if System::Ruby.java?
        return File.read('/proc/cpuinfo').scan(/^processor\s*:/).size if File.exist?('/proc/cpuinfo')

        require 'win32ole'
        # The query answers with a collection of rows, so ask a row for the count rather than the collection.
        count = nil
        WIN32OLE.connect('winmgmts://').ExecQuery('select * from Win32_ComputerSystem').each do |computer_system|
          count ||= computer_system.NumberOfProcessors
        end
        count
      rescue LoadError
        Integer `sysctl -n hw.ncpu 2>/dev/null` rescue 1
      end

    end
  end
end
