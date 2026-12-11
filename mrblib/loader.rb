# frozen_string_literal: true

# What the library calls and mruby does not have. mruby's loader links every file under `lib/` into this build, so a
# name the gem carries is already defined by the time it is asked for: there is nothing for `require` to find, and no
# constant for `autoload` to defer. Both are answered here rather than in the library, which keeps working unchanged on
# an interpreter that has them.

# mruby has neither this class nor an interpreter service, and the library's own fallbacks rescue it by name, so a
# reader that asks for `etc` has to meet a class the rescue list can name.
LoadError = Class.new(StandardError) unless defined?(LoadError)

module Kernel
  # The interpreter services the library asks for and mruby does not offer. Each one has an answer of its own inside
  # the library, which is why answering here is enough: `CPU::Adapter#nprocessors` rescues the missing `Etc`, and
  # `OS.configured` reads the build configuration behind a `defined?`.
  ABSENT = %w[etc rbconfig io/wait].freeze

  # True for a file this build already holds, which is every name under the library's own namespace, and for the
  # services above. Anything else is a fault rather than a shrug: a name nothing linked means a caller expected a
  # library this build does not have.
  def require(name)
    return true if name.to_s.start_with?('system/') || name.to_s == 'system'
    return true if ABSENT.include?(name.to_s)

    raise LoadError, "#{name} is not linked into this build, and mruby has no loader that could find it"
  end
end

class Module
  # mruby has visibility modifiers only for methods it defines itself. Answering the name back is what a full
  # interpreter does, and it is all the library asks of it.
  def private_class_method(*names)
    names.length == 1 ? names.first : names
  end

  # Every constant is defined before its file is asked for, so the definition has already happened. Answering whether
  # it is there is the whole of what this can say, and a name that is not there is left alone rather than raised on:
  # the library registers components it may never be asked for.
  def autoload(name, _path)
    const_defined?(name)
  end
end
