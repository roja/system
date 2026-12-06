# frozen_string_literal: true

require 'system'

# The 0.1.0 calls, kept until 2.0 so that a caller written against the published gem keeps working.
class System
  class << self
    # Get the name of the operating system running on the current host.
    #
    # Delegates to System::OS.name for backwards compatibility with 0.1.0.
    #
    # @return [Symbol] The name of the operating system.
    # @since 0.1.0
    # @deprecated 1.0.0 Use {System::OS.name}; this goes in 2.0.
    def os
      deprecated(:os, 'System::OS.name')
      System::OS.name
    end

    # Get the name of the operating system running on the current host.
    #
    # Delegates to System::OS.name for backwards compatibility with 0.1.0.
    #
    # @return [Symbol] The name of the operating system.
    # @since 0.1.0
    # @deprecated 1.0.0 Use {System::OS.name}; this goes in 2.0.
    def operating_system
      deprecated(:operating_system, 'System::OS.name')
      System::OS.name
    end

    # Check if Ruby is using Java.
    #
    # Delegates to System::Ruby.java? for backwards compatibility with 0.1.0.
    #
    # @return [TrueClass, FalseClass] Is the current Ruby implementation using Java?
    # @since 0.1.0
    # @deprecated 1.0.0 Use {System::Ruby.java?}; this goes in 2.0.
    def java?
      deprecated(:java?, 'System::Ruby.java?')
      System::Ruby.java?
    end

    # Check if Ruby is JRuby.
    #
    # Delegates to System::Ruby.jruby? for backwards compatibility with 0.1.0.
    #
    # @return [TrueClass, FalseClass] Is the current Ruby implementation JRuby?
    # @since 0.1.0
    # @deprecated 1.0.0 Use {System::Ruby.jruby?}; this goes in 2.0.
    def jruby?
      deprecated(:jruby?, 'System::Ruby.jruby?')
      System::Ruby.jruby?
    end

    private

    # Say once per process that a call is going, and name what replaces it, so a caller running a large test suite
    # reads one line rather than one for every call.
    #
    # @param name [Symbol] The deprecated call, without its receiver.
    # @param replacement [String] What to call instead.
    # @return [nil]
    def deprecated(name, replacement)
      @deprecated ||= {}
      return if @deprecated[name]

      @deprecated[name] = true
      warn("System.#{name} is deprecated and will be removed in 2.0; use #{replacement}", :category => :deprecated,
                                                                                          :uplevel => 2)
    end
  end
end

# Constant for backwards compatibility with 0.1.0.
#
# @since 0.1.0
# @deprecated 1.0.0 Use {System} itself; this goes in 2.0.
HostSystem = System
