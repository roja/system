# frozen_string_literal: true

require 'spec_helper'

# Every Windows figure comes from the same interpreter, and it was found through `PATH` and `PATHEXT`, so a
# `powershell.bat` earlier on the path ran in its place. It is named where Windows installs it instead.
RSpec.describe System::Helpers::Powershell do
  around do |example|
    before = ENV.values_at('SystemRoot', 'windir')
    example.run
  ensure
    ENV['SystemRoot'], ENV['windir'] = before
  end

  it 'names the interpreter where Windows installs it' do
    ENV['SystemRoot'] = 'C:/Windows'

    expect(described_class.path).to eq(File.join('C:/Windows', 'System32', 'WindowsPowerShell', 'v1.0',
                                                 'powershell.exe'))
  end

  # Windows sets one or the other of the two variables that name its own directory.
  it 'reads the other name for the Windows directory' do
    ENV.delete('SystemRoot')
    ENV['windir'] = 'D:/WinNT'

    expect(described_class.path).to start_with('D:/WinNT')
  end

  # A host that states neither is a host this cannot be asked about, and the name Windows puts on the path is what
  # this library had before it could name the file.
  it 'falls back to the name on the path where the host states neither' do
    ENV.delete('SystemRoot')
    ENV.delete('windir')

    expect(described_class.path).to eq('powershell')
  end

  # The three adapters that ask Windows a question all go through the path above, so none of them names the interpreter
  # bare and reaches whatever the path resolves to.
  it 'is how every Windows query names the interpreter' do
    library = Pathname.new(__dir__).join('..', '..', 'lib')
    sources = Dir[library.join('**', '*.rb')].reject { |path| path.end_with?('powershell.rb') }

    expect(sources.select { |path| File.read(path).include?("'powershell'") }).to be_empty
  end

  # One query is one process, and the arguments it is given are the ones every adapter needs.
  it 'builds the arguments that run one query' do
    ENV['SystemRoot'] = 'C:/Windows'

    expect(described_class.query('Get-Date')).to eq([described_class.path, '-NoProfile', '-NonInteractive',
                                                     '-Command', 'Get-Date'])
  end
end
