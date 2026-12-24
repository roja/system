# frozen_string_literal: true

class System
  module Helpers
    # An os-release file, read as the shell would read it.
    #
    # os-release(5) specifies the file as shell-compatible variable assignments: one `KEY=value` per line, `#` comment
    # lines and blank lines ignored, and the value plain, in single quotes, or in double quotes where `\"`, `\\`,
    # `` \` `` and `\$` are the escapes. Nothing else happens: no variable is expanded, no command is run, and no shell
    # is started to read it. A line that is none of those is skipped rather than guessed at.
    #
    # @api private
    module OsRelease
      # The escapes a double-quoted value states, and the byte each stands for. A backslash before anything else is the
      # character itself, as the shell leaves it.
      ESCAPES = { '"' => '"', '\\' => '\\', '`' => '`', '$' => '$' }.freeze

      # One assignment: a name the shell would accept, an `=` and the rest of the line.
      ASSIGNMENT = /\A([A-Za-z_]\w*)=(.*)\z/m

      # An unquoted `#` begins a comment where whitespace comes before it, and the value ends there.
      COMMENT = /\s+#.*\z/m

      # The variables a file states, the last assignment of a name winning as it does in the shell.
      #
      # @param [String, nil] text The contents of the file, or nil where there is none.
      # @return [Hash{String => String}]
      def parse(text)
        text.to_s.each_line.with_object({}) do |line, values|
          name, value = assignment(line.strip)
          values[name] = value if name
        end
      end
      module_function :parse

      # The assignment one line makes, or nil where the line states none: a comment, a blank line or a line that is
      # none of the shapes the file allows.
      #
      # @param [String] line
      # @return [Array(String, String), nil]
      def assignment(line)
        return if line.empty? || line.start_with?('#')

        match = ASSIGNMENT.match(line)
        return unless match

        value = value_of(match[2])
        [match[1], value] unless value.nil?
      end
      module_function :assignment

      # A value as the shell reads the three shapes it may take, or nil where it is not closed.
      #
      # @param [String] text
      # @return [String, nil]
      def value_of(text)
        case text[0]
        when "'" then single(text)
        when '"' then double(text)
        else text.sub(COMMENT, '').strip
        end
      end
      module_function :value_of

      # A single-quoted value: every byte between the quotes, with nothing read inside them.
      #
      # @param [String] text
      # @return [String, nil]
      def single(text)
        close = text.index("'", 1)

        text[1...close] if close
      end
      module_function :single

      # A double-quoted value: every byte between the quotes, with the four escapes read and nothing expanded.
      #
      # @param [String] text
      # @return [String, nil]
      def double(text)
        read = +''
        index = 1

        while index < text.length
          byte = text[index]
          return read if byte == '"'

          escaped = ESCAPES[text[index + 1]]
          if byte == '\\' && escaped
            read << escaped
            index += 2
          else
            read << byte
            index += 1
          end
        end

        nil
      end
      module_function :double
    end
  end
end
