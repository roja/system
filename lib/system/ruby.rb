# frozen_string_literal: true

class System
  # Information about the current Ruby interpreter.
  #
  # Each accessor reads one constant the interpreter fixes when it is built, and answers nil where an interpreter does
  # not define it. The methods are written out rather than reflected over the `RUBY_*` constants, so that the surface
  # a caller sees stays still: a reflected surface grows when an interpreter adds a constant and shrinks when one
  # goes, and neither is a release note.
  #
  # @since 0.1.1
  module Ruby
    class << self
      # Get the current Ruby interpreter's copyright.
      #
      # @return [String, nil] nil on an interpreter that does not report one.
      # @example
      #   System::Ruby.copyright # => "ruby - Copyright (C) 1993-2012 Yukihiro Matsumoto"
      # @since 0.1.1
      def copyright
        defined?(RUBY_COPYRIGHT) ? RUBY_COPYRIGHT : nil
      end

      # Get whether the copyright exists.
      #
      # @return [true, false]
      # @since 0.1.3
      def copyright?
        !copyright.nil?
      end

      # Get the current Ruby interpreter's description, which includes the engine, version, release date, revision
      # and platform.
      #
      # @return [String, nil] nil on an interpreter that does not report one.
      # @example
      #   System::Ruby.description # => "ruby 1.9.3p327 (2012-11-10 revision 37606) [x86_64-darwin12.2.0]"
      # @since 0.1.1
      def description
        defined?(RUBY_DESCRIPTION) ? RUBY_DESCRIPTION : nil
      end

      # Get whether the description exists.
      #
      # @return [true, false]
      # @since 0.1.3
      def description?
        !description.nil?
      end

      # Get the current Ruby interpreter's engine.
      #
      # @return [String, nil] nil on an interpreter that does not report one.
      # @example
      #   System::Ruby.engine # => "ruby"
      # @since 0.1.1
      def engine
        defined?(RUBY_ENGINE) ? RUBY_ENGINE : nil
      end

      # Get whether we have information about the engine.
      #
      # @return [true, false]
      # @since 0.1.3
      def engine?
        !engine.nil?
      end

      # Get the version of the engine the interpreter runs, which its own build reports.
      #
      # @return [String, nil] nil on an interpreter that does not report one.
      # @example MRI
      #   System::Ruby.engine_version # => "3.4.13"
      # @example JRuby
      #   System::Ruby.engine_version # => "9.4.5.0"
      # @since 0.1.3
      def engine_version
        defined?(RUBY_ENGINE_VERSION) ? RUBY_ENGINE_VERSION : nil
      end

      # Get whether we have information about the engine version.
      #
      # @return [true, false]
      # @since 0.1.3
      def engine_version?
        !engine_version.nil?
      end

      # Get the current Ruby interpreter's patch-level.
      #
      # @return [Integer, nil] nil on an interpreter that does not report one.
      # @example
      #   System::Ruby.patchlevel # => 286
      # @since 0.1.1
      def patchlevel
        defined?(RUBY_PATCHLEVEL) ? RUBY_PATCHLEVEL : nil
      end

      # Get whether we have information about the patchlevel.
      #
      # @return [true, false]
      # @since 0.1.3
      def patchlevel?
        !patchlevel.nil?
      end

      # Get the system platform the current Ruby interpreter is running on.
      #
      # @return [String, nil] nil on an interpreter that does not report one.
      # @example
      #   System::Ruby.platform # => "x86_64-darwin12.2.0"
      # @since 0.1.1
      def platform
        defined?(RUBY_PLATFORM) ? RUBY_PLATFORM : nil
      end

      # Get whether we have information about the platform.
      #
      # @return [true, false]
      # @since 0.1.3
      def platform?
        !platform.nil?
      end

      # Get the current Ruby interpreter's release date.
      #
      # @return [String, nil] nil on an interpreter that does not report one.
      # @example
      #   System::Ruby.release_date # => "2012-10-12"
      # @since 0.1.1
      def release_date
        defined?(RUBY_RELEASE_DATE) ? RUBY_RELEASE_DATE : nil
      end

      # Get whether we have information about the release date.
      #
      # @return [true, false]
      # @since 0.1.3
      def release_date?
        !release_date.nil?
      end

      # Get the current Ruby interpreter's revision.
      #
      # @return [String, nil] the revision the interpreter was built from, or nil on an interpreter that does not
      #   report one. A String since Ruby 3.0; 0.1.3 documented an Integer and returned whatever the interpreter
      #   defined.
      # @example
      #   System::Ruby.revision # => "48857d6f2e"
      # @since 0.1.1
      def revision
        defined?(RUBY_REVISION) ? RUBY_REVISION : nil
      end

      # Get whether we have information about the revision.
      #
      # @return [true, false]
      # @since 0.1.3
      def revision?
        !revision.nil?
      end

      # Get the current Ruby interpreter's version.
      #
      # @return [String, nil] nil on an interpreter that does not report one.
      # @example
      #   System::Ruby.version # => "1.9.3"
      # @since 0.1.1
      def version
        defined?(RUBY_VERSION) ? RUBY_VERSION : nil
      end

      # Get whether we have information about the version.
      #
      # @return [true, false]
      # @since 0.1.3
      def version?
        !version.nil?
      end

      INTERPRETERS = %i[mri mruby jruby rubinius maglev truffleruby].freeze

      # The names an interpreter reports for itself, where {INTERPRETERS} names it differently. RUBY_ENGINE says
      # "ruby" on MRI, and 0.1.3 published the list's own name for it; the constant itself is new, so that a caller can
      # see the whole mapping rather than only the name it answers.
      #
      # @since 1.0.0
      ENGINE_NAMES = {
        :ruby => :mri,
        :rbx => :rubinius
      }.freeze

      # Get the current Ruby interpreter's name.
      #
      # The name is fixed when the interpreter is built, so it is read once per process and answered from memory after
      # that: a caller in a loop pays for it once.
      #
      # @return [nil, Symbol] A symbol from the {INTERPRETERS} list or nil if unknown.
      # @example
      #   System::Ruby.name # => :mri
      # @since 0.1.3
      def name
        return @name if defined?(@name)

        @name = engine? ? ENGINE_NAMES.fetch(engine.to_sym, engine.to_sym) : nil
      end

      LANGUAGES = {
        :c => %i[mri mruby],
        :cpp => [:rubinius],
        :java => [:jruby],
        :smalltalk => [:maglev]
      }.freeze

      # Get the language the current Ruby interpreter was built in.
      #
      # The language follows the name, which cannot change between two calls in one process, so the answer is read once
      # and kept with it.
      #
      # @return [nil, Symbol] A symbol from the {LANGUAGES} hash's keys or nil if unknown.
      # @example MRI
      #   System::Ruby.language # => :c
      # @example JRuby
      #   System::Ruby.language # => :java
      # @since 0.1.3
      def language
        return @language if defined?(@language)

        found = LANGUAGES.find { |_, interpreters| interpreters.include?(name) }

        @language = found.nil? ? nil : found[0]
      end

      # Get if the current Ruby interpreter is built on Java.
      #
      # @return [true, false]
      # @since 0.1.1
      def java?
        language == :java
      end

      # Get if the current Ruby interpreter is built on C or C++.
      #
      # @return [true, false]
      # @since 0.1.3
      def ruby?
        %i[c cpp].include?(language)
      end

      # Get if the current Ruby interpreter is JRuby.
      #
      # @return [true, false]
      # @since 0.1.1
      def jruby?
        name == :jruby
      end
    end
  end
end
