# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

# `System::Environment` answers about the process's own environment, so a spec presents a host by setting `ENV` and
# restoring it afterwards rather than by standing anything in for the platform. The last example asks the platform's
# own tool for the same fact, which is what a parser that drifts from its platform is caught by.
RSpec.describe System::Environment do
  around do |example|
    before = ENV.to_h
    example.run
  ensure
    ENV.replace(before)
  end

  # A name no host sets, so "not present" is a fact rather than a guess about the runner.
  def absent
    'SYSTEM_SPEC_ABSENT_VARIABLE'
  end

  # Removing a variable from a host that names its variables in either case is removing every name it could be held
  # under: Windows keeps the search path as `Path`, and deleting `PATH` alone leaves it there.
  def forget(name)
    ENV.keys.select { |key| key.casecmp?(name) }.each { |key| ENV.delete(key) }
  end

  def tool(*command)
    IO.popen(command, :err => File::NULL, &:read).to_s
  rescue SystemCallError
    nil
  end

  # The variables the platform's own tool reports, as the name each is held under and the value beside it, which is
  # the same list `ENV` holds. A value may hold an `=`, and the search path of a Windows runner does, so a line is
  # split on the first one rather than on all of them. `cmd /c set` prints a drive's current directory as
  # `=C:=C:\somewhere`, whose name is empty, so a line with no name is not a variable.
  def platform_variables
    command = System::OS.windows? ? ['cmd', '/c', 'set'] : ['env']

    tool(*command).to_s.lines.filter_map do |line|
      name, value = line.chomp.split('=', 2)

      [name.strip, value] if value && !name.to_s.strip.empty?
    end.to_h
  end

  describe '.exist?' do
    it 'answers true for a variable the process holds' do
      ENV['SYSTEM_SPEC_PRESENT'] = 'yes'

      expect(described_class.exist?('SYSTEM_SPEC_PRESENT')).to be(true)
    end

    it 'answers false for a variable no host sets' do
      ENV.delete(absent)

      expect(described_class.exist?(absent)).to be(false)
    end

    it 'answers whether the environment holds any variable at all when given no name' do
      expect(described_class.exist?).to be(true)

      ENV.clear

      expect(described_class.exist?).to be(false)
    end

    it 'reads a symbol and a padded string as the variable they name' do
      ENV['SYSTEM_SPEC_PRESENT'] = 'yes'

      expect(described_class.exist?(:SYSTEM_SPEC_PRESENT)).to be(true)
      expect(described_class.exist?(' SYSTEM_SPEC_PRESENT ')).to be(true)
    end

    # `EDITOR=` is how a shell clears a variable for a child while still setting it, so the process holds it and `ENV`
    # says so; answering false would send a caller down the branch for a host without the variable. It is the same
    # reading `.path?` states for a search path held empty.
    it 'answers true for a variable held with an empty value' do
      ENV['SYSTEM_SPEC_PRESENT'] = ''

      expect(described_class.exist?('SYSTEM_SPEC_PRESENT')).to be(true)
    end
  end

  describe '.path' do
    it 'answers the search path the process was given' do
      ENV['PATH'] = '/one:/two'

      expect(described_class.path).to eq('/one:/two')
      expect(described_class.path?).to be(true)
    end

    # An empty search path is a search path: `PATH=` holds one entry, the current directory, which is how a shell
    # reads it and how `.executable_exists?` reads the same entry. The variable is held, so the answer is true.
    it 'answers true where the search path is held but empty' do
      ENV['PATH'] = ''

      expect(described_class.path).to eq('')
      expect(described_class.path?).to be(true)
    end

    # Windows holds a variable's name in either case, and it sets the search path as `Path`. An interpreter that does
    # not normalise the names answers nothing for `PATH`, which is what a JVM on Windows did: no search path, so no
    # executable on it. The host is presented as Windows, so the branch that reads the name runs on every runner.
    it 'answers the search path where a Windows host names it Path' do
      allow(System::OS).to receive(:windows?).and_return(true)
      ENV.delete('PATH')
      ENV['Path'] = '/one:/two'

      expect(described_class.path).to eq('/one:/two')
      expect(described_class.path?).to be(true)
    end

    it 'answers nil and false on a host with no search path' do
      forget('PATH')

      expect(described_class.path).to be_nil
      expect(described_class.path?).to be(false)
    end
  end

  # The locale is three variables and POSIX reads them in one order, so an example that presents a locale removes all
  # three first: the runner's own locale beside the one an example sets is a locale neither of them states.
  describe '.language' do
    def forget_locale
      %w[LC_ALL LC_MESSAGES LANG].each { |name| forget(name) }
    end

    # The table, one example per row, so a row that drifts fails by the value it names:
    # `spec/fixtures/environment/locales.txt` holds a value a host may state and the language it names, read from
    # POSIX's locale name and ISO 639-1's codes rather than from this library.
    rows = Pathname.new(__dir__).join('..', 'fixtures', 'environment', 'locales.txt').read.lines.filter_map do |line|
      next if line.start_with?('#') || line.strip.empty?

      value, answer = line.split
      [value, answer == 'nil' ? nil : answer.to_sym]
    end

    rows.each do |value, answer|
      it "names #{value} as #{answer.inspect}" do
        forget_locale
        ENV['LANG'] = value

        expect(described_class.language).to eq(answer)
      end
    end

    # POSIX's own order: `LC_ALL` overrides every category, `LC_MESSAGES` names the messages category and `LANG` is what
    # is left. Three variables are set at once and two of them to different languages, so an answer that read another
    # variable first is a different answer rather than the same one by luck.
    it 'reads LC_ALL before LC_MESSAGES before LANG' do
      forget_locale
      ENV['LANG'] = 'de_DE.UTF-8'
      ENV['LC_MESSAGES'] = 'pt_BR'

      expect(described_class.language).to eq(:pt)

      ENV['LC_ALL'] = 'ja_JP.UTF-8'

      expect(described_class.language).to eq(:ja)
    end

    # A higher variable that names no language still decides, because the process runs in the locale it names: the two
    # locales are set and the answer is neither language but the absence of one.
    it 'lets a locale that names no language win over one that does' do
      forget_locale
      ENV['LANG'] = 'de_DE.UTF-8'
      ENV['LC_ALL'] = 'C'

      expect(described_class.language).to be_nil
    end

    # POSIX reads an empty `LC_ALL` as unset, and glibc treats the other two the same way, which is what an image that
    # exports `LANG=` for a child and a shell that clears a variable both leave behind: a variable held empty names no
    # locale, so the next one decides rather than the answer being nil.
    it 'reads past a variable held empty, as POSIX reads an empty LC_ALL' do
      forget_locale
      ENV['LC_ALL'] = ''
      ENV['LC_MESSAGES'] = ''
      ENV['LANG'] = 'de_DE.UTF-8'

      expect(described_class.language).to eq(:de)
    end

    it 'answers nothing on a host with no locale variable at all' do
      forget_locale

      expect(described_class.language).to be_nil
    end

    # The method answers one language and takes no arguments: 0.1.0 documented `OS.language` with `:iso_639` and flags
    # for the territory and the codeset, and a locale's territory is not a language's fact.
    it 'takes no arguments' do
      expect(described_class.method(:language).arity).to eq(0)
    end
  end

  describe '.executable_exists?' do
    # A file the platform will call executable: the execute bits on a UNIX, and a name Windows' own list of
    # extensions accepts.
    def write_executable(directory, name)
      path = File.join(directory, name)
      File.write(path, '')
      File.chmod(0o755, path)
      path
    end

    around do |example|
      Dir.mktmpdir('environment-spec') do |directory|
        @directory = directory
        example.run
      end
    end

    it 'finds an executable in a directory on the search path' do
      name = System::OS.windows? ? 'found-probe.exe' : 'found-probe'
      write_executable(@directory, name)
      ENV['PATH'] = [@directory, ENV.fetch('PATH', nil)].join(File::PATH_SEPARATOR)

      expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(true)
    end

    # A directory carries the execute bits on a UNIX, so the answer rests on its candidate being a file as well as
    # executable. The two shapes stand side by side here, a directory of the name in one entry and the executable of
    # the same name in the next, so an answer that stopped at the directory would report a command missing that a
    # shell finds.
    it 'walks past a directory on the search path to the executable of the same name' do
      name = System::OS.windows? ? 'shadow-probe.exe' : 'shadow-probe'
      shadowed = File.join(@directory, 'shadowed')
      found = File.join(@directory, 'found')
      Dir.mkdir(shadowed)
      Dir.mkdir(found)
      Dir.mkdir(File.join(shadowed, name))
      write_executable(found, name)

      ENV['PATH'] = [shadowed, found].join(File::PATH_SEPARATOR)
      expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(true)

      ENV['PATH'] = shadowed
      expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(false)
    end

    # Windows is the platform that needs the extension search, and presenting the host as Windows runs it on every
    # runner: a caller asking for `probe` means the `probe.exe` that is on the search path.
    it 'searches the extensions Windows lists, on a host presented as Windows' do
      allow(System::OS).to receive(:windows?).and_return(true)
      write_executable(@directory, 'extension-probe.exe')
      ENV['PATH'] = [@directory, ENV.fetch('PATH', nil)].join(File::PATH_SEPARATOR)

      expect(described_class.executable_exists?('extension-probe')).to be(true)
    end

    it 'does not find a file in a directory that is not on the search path' do
      name = System::OS.windows? ? 'hidden-probe.exe' : 'hidden-probe'
      write_executable(@directory, name)

      expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(false)
    end

    it 'does not find a file on the search path that is not executable' do
      # Windows has no execute bit, and decides by the name's extension instead, which the extension example above
      # covers: a file there is executable whatever its mode says.
      skip 'Windows marks a file executable by its extension, not by its mode' if System::OS.windows?

      name = 'not-executable-probe'
      path = File.join(@directory, name)
      File.write(path, '')
      File.chmod(0o644, path)
      ENV['PATH'] = [@directory, ENV.fetch('PATH', nil)].join(File::PATH_SEPARATOR)

      expect(described_class.executable_exists?(name)).to be(false)
    end

    it 'searches every directory on the search path, not only the first' do
      other = File.join(@directory, 'later')
      Dir.mkdir(other)
      name = System::OS.windows? ? 'later-probe.exe' : 'later-probe'
      write_executable(other, name)
      ENV['PATH'] = [File.join(@directory, 'first'), other].join(File::PATH_SEPARATOR)
      Dir.mkdir(File.join(@directory, 'first'))

      expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(true)
    end

    # An empty entry is the current directory wherever it sits on the path, and the trailing position is the one
    # `split` drops unless it is asked to keep it: a shell reads `PATH=/usr/bin:` as `/usr/bin` and then this
    # directory, the same way round as `PATH=:/usr/bin` is read the other way.
    it 'reads an empty entry at the end of the search path as the current directory' do
      name = System::OS.windows? ? 'trailing-probe.exe' : 'trailing-probe'
      write_executable(@directory, name)
      ENV['PATH'] = [File.join(@directory, 'nowhere'), nil].join(File::PATH_SEPARATOR)

      Dir.chdir(@directory) do
        expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(true)
      end
    end

    # A shell searches the path for a name without a separator in it, and takes a name with one as the file the caller
    # means, which is why an absolute path was never found here: it was joined onto every directory on the path.
    it 'answers for a path the caller named in full, without searching the path' do
      ENV['PATH'] = File.join(@directory, 'nowhere')

      expect(described_class.executable_exists?(RbConfig.ruby)).to be(true)
      expect(described_class.executable_exists?(File.join(@directory, 'missing', 'probe'))).to be(false)
    end

    # Windows separates the directories of a path with a backslash, which `File::SEPARATOR` is not there, so a name
    # holding one was joined onto every entry of the search path and the file the caller named was never checked. The
    # separator is stubbed, so the branch that reads it runs on every runner.
    it 'treats the platform alternative separator as naming a file, not a name to search for' do
      stub_const('File::ALT_SEPARATOR', '!')
      # Windows calls a file executable by its extension, so the probe carries one there.
      name = System::OS.windows? ? 'probe!nested.exe' : 'probe!nested'
      write_executable(@directory, name)
      ENV['PATH'] = File.join(@directory, 'nowhere')

      Dir.chdir(@directory) do
        expect(described_class.executable_exists?(name)).to be(true)
      end
    end

    # An empty entry on the search path is the current directory, which is what `PATH=:/usr/bin` states.
    it 'treats an empty entry on the search path as the current directory' do
      name = System::OS.windows? ? 'here-probe.exe' : 'here-probe'
      write_executable(@directory, name)
      ENV['PATH'] = ['', File.join(@directory, 'nowhere')].join(File::PATH_SEPARATOR)

      Dir.chdir(@directory) do
        expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(true)
      end
    end

    it 'answers false on a host with no search path' do
      forget('PATH')

      expect(described_class.executable_exists?('ruby')).to be(false)
    end

    # A full interpreter can test a file itself, so the search path is walked here and no child is started for it: the
    # call a caller makes a thousand times stays a walk over a list it already holds.
    it 'asks no child where the interpreter can test a file itself' do
      name = System::OS.windows? ? 'direct-probe.exe' : 'direct-probe'
      write_executable(@directory, name)
      ENV['PATH'] = [@directory, ENV.fetch('PATH', nil)].join(File::PATH_SEPARATOR)

      allow(System::Helpers::Child).to receive(:run)

      expect(described_class.executable_exists?(name.delete_suffix('.exe'))).to be(true)
      expect(System::Helpers::Child).not_to have_received(:run)
    end

    # An embedded build carries no `File.executable?`, so nothing there can test a file, and the shell is the one thing
    # on that host that knows what a search path holds. What the child runs is the walk this module makes itself rather
    # than the shell's own search, which answers a builtin's own name and, on bash, the path of a file that is only
    # readable. The name arrives as an argument rather than as part of the command, so a name holding a shell's
    # punctuation is read as the one word it is.
    context 'on an interpreter that cannot test a file' do
      before { allow(File).to receive(:executable?).and_raise(NoMethodError) }

      it 'walks the path inside the shell, one child, with the name as an argument' do
        allow(System::Helpers::Child).to receive(:run).and_return("/usr/bin/ls\n")

        expect(described_class.executable_exists?('ls')).to be(true)
        expect(System::Helpers::Child).to have_received(:run)
          .with('sh', '-c', a_string_including('for d in $PATH'), 'sh', 'ls').once
      end

      # The known fault, asked of a real shell rather than a stand-in: a command this host has answers true, and one
      # no host has answers false, rather than the nil that would say nothing and the true that would say everything.
      it 'answers true for a command the host has and false for one it does not' do
        skip 'only a POSIX host has the shell this route runs' unless System::OS.unix?
        skip 'this host cannot read what a child writes' unless ChildOutput.reads?

        expect(described_class.executable_exists?('ls')).to be(true)
        expect(described_class.executable_exists?('a-command-no-host-has')).to be(false)
      end

      # A shell runs some names itself, and its own search answers its own name for them: `command -v cd` prints `cd`
      # and `command -v echo` prints `echo`. What a caller may run is the file, and the two names split here: `cd` is a
      # builtin with no file on Linux and a file at `/usr/bin/cd` on the BSDs, and `echo` is a builtin beside a
      # coreutils file on every host, so the expected answer is what this host holds rather than a fixed one. Read from
      # the mode bits, because this context stubs `File.executable?` to raise.
      it 'answers what the host holds for the names a shell runs itself' do
        skip 'only a POSIX host has the shell this route runs' unless System::OS.unix?
        skip 'this host cannot read what a child writes' unless ChildOutput.reads?

        def host_holds?(name)
          ENV.fetch('PATH', '').split(File::PATH_SEPARATOR, -1).any? do |directory|
            path = File.join(directory.empty? ? '.' : directory, name)

            File.file?(path) && File.stat(path).mode.anybits?(0o111)
          end
        end

        expect(described_class.executable_exists?('cd')).to be(host_holds?('cd'))
        expect(described_class.executable_exists?('echo')).to be(host_holds?('echo'))
        expect(host_holds?('echo')).to be(true)
      end

      # A file the shell may read and not execute is the other name a shell's own search can call runnable: bash
      # prints its path for `command -v` outside POSIX mode, and answers nothing through the `sh` this route runs. The
      # walk decides it by the execute bits rather than by which shell answered, so the answer is the one a full
      # interpreter gives on every host rather than on some of them.
      it 'answers false for a file on the search path that is only readable' do
        skip 'only a POSIX host decides this by the execute bits' if System::OS.windows?
        skip 'this host cannot read what a child writes' unless ChildOutput.reads?

        path = File.join(@directory, 'only-readable-probe')
        File.write(path, '')
        File.chmod(0o644, path)
        ENV['PATH'] = [@directory, ENV.fetch('PATH', nil)].join(File::PATH_SEPARATOR)

        expect(described_class.executable_exists?('only-readable-probe')).to be(false)
      end

      # A name holding a separator is the file the caller named rather than a word to look up, so it keeps the route
      # it has: the file is tested where the interpreter can test it, and the answer is nil where it cannot, rather
      # than one child started per directory of a search path the name was never on.
      it 'answers nil rather than a child run for a name that holds a separator' do
        allow(System::Helpers::Child).to receive(:run)

        expect(described_class.executable_exists?(File.join('somewhere', 'probe'))).to be_nil
        expect(System::Helpers::Child).not_to have_received(:run)
      end
    end

    # Every example above walks a search path it wrote itself, so the route a full interpreter takes is held against no
    # host's own search: a walk agreeing only with its own probes would stay green while this library and the shell
    # disagreed about what a path holds. The host's search is asked here, over the path this process was given.
    context 'against the search the host makes itself' do
      before { skip 'this host cannot read what a child writes' unless ChildOutput.reads? }

      # The search this host makes of the path it was given: `command -v`, which POSIX's `command` specifies as the
      # test of what a shell would run, through the shell a UNIX host starts children through, and `where`, which is
      # the search Windows makes of `PATH` and `PATHEXT`.
      def host_finds?(name)
        found = if System::OS.windows?
                  System::Helpers::Child.run('where', name)
                else
                  System::Helpers::Child.run('sh', '-c', 'command -v "$1"', 'sh', name)
                end

        !found.to_s.strip.empty?
      end

      # A name every host of its class carries, the same name in another case, and one no host has. The case is where
      # a library that folded a name would answer true for one the host has nothing to run, and the answer asserted is
      # the host's rather than a boolean written here, so a volume that ignores case and one that does not both hold.
      it "agrees with the host's own search of the path this process was given" do
        wanted = System::OS.windows? ? 'cmd' : 'ls'
        skip 'this host states no search of its own' unless host_finds?(wanted)

        [wanted, wanted.upcase, 'a-command-no-host-has'].each do |name|
          stated = host_finds?(name)
          ours = described_class.executable_exists?(name)

          expect(ours).to eq(stated), "#{name}: the host's own search says #{stated}"
        end
      end
    end
  end

  # A host with no environment at all is the shape `exist?` guards against, and no interpreter to hand is one: this
  # presents it by removing the constant in a child and asking the library there. The five answers have to agree with
  # each other, because a host holding nothing is the one case where a caller cannot read a difference between "no such
  # variable" and "no environment to ask": asking has to answer nothing, rather than raise where the method documents an
  # answer.
  describe 'a process with no environment at all' do
    # Where a child interpreter finds the tree under test.
    def lib
      Pathname.new(__dir__).join('..', '..', 'lib').expand_path.to_s
    end

    def answers
      script = <<~RUBY
        Object.send(:remove_const, :ENV)
        require 'system'
        puts [System::Environment.exist?, System::Environment.path, System::Environment.path?,
              System::Environment.executable_exists?('ruby'), System::Environment.language].inspect
      RUBY

      output, status = InlineScript.run(script, '-I', lib)
      raise "the run failed: #{output}" unless status.success?

      output.lines.last.chomp
    end

    it 'answers nothing from every reader rather than raising, and agrees with exist?' do
      expect(answers).to eq('[false, nil, false, false, nil]')
    end
  end

  # The one example that asks the platform, rather than presenting one: the environment the gem reads has to be the
  # environment the platform's own tool prints.
  it "reads the same variables the platform's own tool prints" do
    reported = platform_variables

    skip 'no platform tool answered' if reported.empty?

    reported.keys.first(3).each { |name| expect(described_class.exist?(name)).to be(true) }
    expect(described_class.exist?(absent)).to be(false)
  end

  # The value, not only the name. The four examples above present the host, so a reader answering a string the process
  # was never given agrees with every one of them; the platform's own tool prints the value the process was handed, and
  # that is what a caller is promised. Windows holds the search path under the name it chose and names its variables in
  # either case, so the name is matched without case there and exactly everywhere else.
  it "answers the search path's value the platform's own tool prints" do
    reported = platform_variables

    skip 'no platform tool answered' if reported.empty?

    name = reported.keys.find { |key| System::OS.windows? ? key.casecmp?('PATH') : key == 'PATH' }
    skip 'the platform states no search path' if name.nil?

    expect(described_class.path).to eq(reported[name])
  end
end
