# System includes
require 'rbconfig'
require 'pathname'

require 'system/version'

# There is deliberately no `java_import java.lang.System` here. On JRuby it replaced this library's own `System` with the
# Java proxy class, because the import ran after `system/version` had defined the Ruby one, and every module below it
# went missing. JRuby reaches the JVM's class as `java.lang.System` without an import.

# Prepare LOAD_PATH
__LIB__ ||= Pathname.new(__FILE__).dirname
$:.unshift(__LIB__.to_s) unless $:.include?(__LIB__.to_s)

# System is a cross-platform and cross-implementation interface to gather system information from the current host.
#
# System offers a simple to use interface to gather an array of information including; OS, CPU, Filesystem, etc..
#
# @since 0.1.0
class System
end

# Local includes
require 'system/helpers/child'
require 'system/helpers/powershell'
require 'system/ruby'
require 'system/os'
require 'system/cpu'
require 'system/memory'
require 'system/uptime'
require 'system/load_average'
require 'system/filesystem'
require 'system/environment'
require 'system/dimensions'
require 'system/backwards_compatibility'
