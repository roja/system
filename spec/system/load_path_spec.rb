# frozen_string_literal: true

require 'spec_helper'
require 'open3'

# Requiring the library used to add its own directory to the front of `$LOAD_PATH`, which RubyGems has already done by
# the time an application requires the gem, and which puts this library's directory ahead of whatever the application
# chose. A library that rearranges the caller's load path is one an application cannot order.
RSpec.describe 'requiring the library' do
  def lib
    Pathname.new(__dir__).join('..', '..', 'lib').expand_path
  end

  it 'writes nothing to the load path' do
    writing = Dir[lib.join('**', '*.rb')].select do |path|
      File.read(path, :encoding => Encoding::UTF_8).match?(/\$LOAD_PATH\s*(<<|\.unshift|\.push)|\$:\s*(<<|\.unshift|\.push)/)
    end

    expect(writing).to be_empty
  end

  # The directory still has to be found the way a caller finds it, which is by name once RubyGems has put the gem's lib
  # on the path.
  it 'loads by name from a directory given to the interpreter, without adding one of its own' do
    script = 'before = $LOAD_PATH.dup; require "system"; ' \
             'print [defined?(System::VERSION), $LOAD_PATH == before].inspect'
    output, status = Open3.capture2e(RbConfig.ruby, '-I', lib.to_s, '-e', script)

    expect(status).to be_success, output
    expect(output).to eq('["constant", true]')
  end
end
