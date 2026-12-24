# frozen_string_literal: true

# Stands in for {System::OS::Adapter} with the text of an os-release file chosen by the example, so every distribution
# is asserted on every runner. `asked` records how often the product code reached for the file, which is what proves it
# is read once.
class OsReleaseFixtureAdapter
  # The text the host keeps, or nil where it keeps no file.
  attr_reader :asked

  def initialize(text)
    @text = text
    @asked = 0
  end

  def os_release
    @asked += 1
    @text
  end
end
