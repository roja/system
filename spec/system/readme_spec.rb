# frozen_string_literal: true

require 'spec_helper'

# The README's example is the only documentation most callers read, so a call it makes has to keep working: a method
# renamed or removed on this side fails here rather than in their application.
RSpec.describe 'the README example' do
  # The README is UTF-8 by definition, whatever locale the suite runs under.
  def readme
    File.read(Pathname.new(__dir__).join('..', '..', 'README.md'), :encoding => Encoding::UTF_8)
  end

  # The ruby block under Usage, which is the one a caller copies out.
  def example
    usage = readme[/^## Usage$(.*)\z/m, 1]

    usage[/^```ruby\n(.*?)^```/m, 1]
  end

  it 'runs against this library, in a fresh interpreter' do
    lib = Pathname.new(__dir__).join('..', '..', 'lib').expand_path

    output = IO.popen([RbConfig.ruby, '-I', lib.to_s, '-e', example], :err => %i[child out], &:read)

    expect($?).to be_success, "the README example failed:\n#{output}"
  end
end
