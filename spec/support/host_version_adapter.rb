# frozen_string_literal: true

# Stands in for {System::OS::Adapter} with the answers each platform states its product version in, chosen by the
# example: the text of an os-release file on Linux and FreeBSD, `sw_vers -productVersion` on a Mac and the Windows
# operating system class's `Version`. `asked` records which of them the product code reached for, so an example can show
# that a platform with no source starts no child.
class HostVersionAdapter
  # Every answer the product code may ask for, all unknown until the example sets one.
  ANSWERS = %i[os_release sw_vers windows_version].freeze

  def initialize(answers = {})
    @answers = answers
    @asked = []
  end

  # The sources the product code consulted, in the order it consulted them.
  #
  # @return [Array<Symbol>]
  attr_reader :asked

  ANSWERS.each do |source|
    define_method(source) do
      @asked << source
      @answers[source]
    end
  end
end
