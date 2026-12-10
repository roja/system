# frozen_string_literal: true

# System includes
require 'rbconfig'

require 'system/version'

# There is deliberately no `java_import java.lang.System` here. On JRuby it replaced this library's own `System` with
# the Java proxy class, because the import ran after `system/version` had defined the Ruby one, and every module below
# it went missing. JRuby reaches the JVM's class as `java.lang.System` without an import.

# System gathers what the host it runs on reports, across the platforms and interpreters the README supports.
#
# System offers a simple to use interface to gather an array of information including; OS, CPU, Filesystem, etc..
#
# Each component below is registered rather than read: the constant resolves exactly as it did, and the file behind it
# is read the first time a caller names it, so a process that asks one question pays for the files that answer it and no
# others. `rbconfig` and the version are read above, because the entry point itself needs them.
#
# @since 0.1.0
class System
  # The helpers are one namespace across three files, so the namespace is declared here and each file registers under
  # it.
  module Helpers
    autoload :Child, 'system/helpers/child'
    autoload :Powershell, 'system/helpers/powershell'
    autoload :HasAttributes, 'system/helpers/has_attributes'
  end

  autoload :Ruby, 'system/ruby'
  autoload :OS, 'system/os'
  autoload :CPU, 'system/cpu'
  autoload :Memory, 'system/memory'
  autoload :Uptime, 'system/uptime'
  autoload :LoadAverage, 'system/load_average'
  autoload :Filesystem, 'system/filesystem'
  autoload :Environment, 'system/environment'
  # The short name a caller may use for `Environment`, written in the file beside it.
  autoload :Env, 'system/environment'
  autoload :Dimensions, 'system/dimensions'
end

# The 0.1 layer is read here rather than registered: its calls are class methods, and a method cannot be registered for
# a later read the way a constant can.
require 'system/backwards_compatibility'
