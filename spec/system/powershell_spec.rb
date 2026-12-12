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

  # What a tool prints, or nil where this host cannot start it.
  def tool(*command)
    IO.popen({ 'LC_ALL' => 'C' }, command, :err => File::NULL, &:read).to_s.strip
  rescue SystemCallError
    nil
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

  # A variable that is set and empty is not an answer, and the other name is: a path built from nothing is
  # `/System32/WindowsPowerShell/v1.0/powershell.exe`, which is not where this host keeps its interpreter.
  it 'ignores a Windows directory variable that is set but empty' do
    ENV['SystemRoot'] = ''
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

  # The file is where Windows keeps it, and only a Windows host can say so: every example above composes the string
  # from a directory it presented, so a module naming a file that is not there agrees with all of them. A host with
  # PowerShell 7 alone, an image whose interpreter was removed, or an interpreter whose `System32` is redirected then
  # answers no Windows figure at all, and the module exists so that a `powershell.bat` earlier on the path cannot
  # answer instead.
  it 'names a file this host has, and the one Windows reports for the command' do
    skip 'only Windows installs the interpreter there' unless System::OS.windows?

    expect(File.file?(described_class.path)).to be(true)

    reported = tool('powershell', '-NoProfile', '-NonInteractive', '-Command', '(Get-Command powershell).Source')
    skip 'this host cannot start the interpreter to ask where it is' if reported.to_s.empty?

    # Windows compares a path without case and without caring which separator was written, and the two sides spell
    # this one differently: `File.join` builds `C:\Windows/System32/...` and the host answers it in its own form.
    expect(File.expand_path(described_class.path).casecmp?(File.expand_path(reported))).to be(true)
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

  # Starting this interpreter costs more than every other child the library runs, and it once passed the default
  # deadline on a loaded runner, which killed two right answers in a single cell of the matrix. So the deadline is
  # decided here and every source takes it: drop the keyword from one source and its example below fails rather than a
  # runner killing an answer the platform gave.
  describe 'the deadline every query is given' do
    # The deadline a child was given, recorded as the sources ask for it.
    def deadlines_from(stub_answer)
      deadlines = []

      allow(System::Helpers::Child).to receive(:run) do |*_command, **options|
        deadlines << options[:deadline]
        stub_answer
      end

      deadlines
    end

    it 'gives the interpreter the deadline this module decides, not the default' do
      deadlines = deadlines_from("C|53687091200\r\n")

      described_class.run('Get-Volume')

      expect(deadlines).to eq([described_class::DEADLINE])
    end

    it 'decides a deadline the interpreter can start inside, which the default is not' do
      expect(described_class::DEADLINE).to be > System::Helpers::Child::DEADLINE
    end

    it 'gives the boot-time query that deadline' do
      deadlines = deadlines_from('133000000000000000')

      System::Uptime::Adapter.new.windows_boot_time

      expect(deadlines).to eq([described_class::DEADLINE])
    end

    it 'gives the memory query that deadline' do
      deadlines = deadlines_from("16777216 8388608\r\n")

      System::Memory::Adapter.new.windows_memory

      expect(deadlines).to eq([described_class::DEADLINE])
    end

    it 'gives the volume query that deadline' do
      deadlines = deadlines_from("C|53687091200\r\n")

      System::Filesystem::Adapter.new.volumes

      expect(deadlines).to eq([described_class::DEADLINE])
    end
  end
end
