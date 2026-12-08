# frozen_string_literal: true

require 'open3'
require 'rbconfig'

# A Ruby script, run in a fresh interpreter.
#
# A script handed to an interpreter with `-e` travels on its command line, and a command line does not carry one
# intact everywhere: Windows serves an interpreter through a batch file, and the shell that reads that command line
# takes a double quote as quoting and drops it, so `require 'system'` arrives as `require system` and the interpreter
# runs a program nobody wrote. An example reading the failure that follows reads the carrier rather than the library.
#
# Standard input carries a script as the bytes it was written as, whatever quotes and newlines it holds, so an example
# that runs one hands it over that way and keeps its command line to paths and flags.
module InlineScript
  # Run a script in a fresh interpreter, and answer what it wrote and how it ended.
  #
  # @param source [String] the script.
  # @param arguments [Array<String>] what the interpreter is given before the script, such as `-I` and a directory.
  # @param environment [Hash] what the child's environment replaces, or adds to.
  # @param chdir [String, nil] the directory the child runs in.
  # @return [Array(String, Process::Status)] both streams of what it wrote, and how it ended.
  def self.run(source, *arguments, environment: {}, chdir: nil)
    options = { :stdin_data => source }
    options[:chdir] = chdir unless chdir.nil?

    Open3.capture2e(environment, RbConfig.ruby, *arguments, '-', options)
  end
end
