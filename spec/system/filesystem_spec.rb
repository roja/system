# frozen_string_literal: true

require 'spec_helper'

# The recorded answers live in spec/fixtures/filesystem: `df_kP_linux.txt` holds rows in the shape `df -kP` prints on
# Linux, `df_kP_macos.txt` the shape it prints on macOS, including the `map auto_home` device and a mount point with a
# space in it, `df_kP_linux_nonascii.txt` a name outside ASCII as GNU `df` prints it, which is the bytes
# themselves, and `volumes_windows.txt` the drive letter and size the Windows volume class reports.
RSpec.describe System::Filesystem do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'filesystem', name).read
  end

  describe '.mounts' do
    # Every caller wants the list first, so on the host the suite runs on it has to be a list of mounts with a size.
    it 'reports the mount points of this host with their devices and sizes' do
      skip 'this host cannot read what a child writes' unless ChildOutput.reads?
      mounts = described_class.mounts

      expect(mounts).not_to be_empty
      expect(mounts).to all(be_a(System::Filesystem::Mount))
      expect(mounts.map(&:device)).to all(be_a(String))
      expect(mounts.map(&:path)).to all(be_a(String))
      expect(mounts.map(&:size_bytes)).to all(be_a(Integer).and(be >= 0))
    end

    context 'when the host is presented by fixtures' do
      def present(answers = {})
        described_class.adapter = HostFixtureAdapter.new(answers)
      end

      after { described_class.adapter = described_class::Adapter.new }

      # `df` states 1024-byte blocks, so the size a caller reads in bytes is that number multiplied out.
      it 'reads each Linux mount from df -kP and answers its size in bytes' do
        present(:df => fixture('df_kP_linux.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.path, mount.size_bytes] }.first(2))
          .to eq([['/dev/sda1', '/', 31_457_280 * 1024],
                  ['none', '/dev', 492 * 1024]])
      end

      # The device column can hold a space (`map auto_home`) and so can the mount point, so the parse runs back from
      # the numeric columns rather than splitting on whitespace from the left.
      it 'reads a device and a mount point that hold a space on macOS' do
        present(:df => fixture('df_kP_macos.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.path] })
          .to eq([['/dev/disk3s1s1', '/'],
                  ['devfs', '/dev'],
                  ['/dev/disk3s6', '/System/Volumes/VM'],
                  ['map auto_home', '/System/Volumes/Data/home'],
                  ['/dev/disk4s1', '/Volumes/Time Machine']])
      end

      # Windows names a volume by its drive letter, and the root of that volume is the mount point a caller joins to.
      # A `df -P` row for a filesystem that cannot state its size prints a dash in every numeric column, and dropping
      # such a row says the mount point is not mounted at all.
      it 'keeps a mount whose table states no size, and answers no size for it' do
        present(:df => fixture('df_kP_network.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.path, mount.size_bytes] })
          .to eq([['server:/export', '/mnt/net', nil], ['/dev/disk1s1', '/', 488_245_288 * 1024]])
      end

      # The fourth column of `df -kP` is the space an unprivileged process may still write, in the same 1024-byte
      # blocks as the size, and it sits where the parse already reads: the figure a deploy checks before it writes.
      it 'answers the space df states as available on each mount, in bytes' do
        available = lambda do |name|
          present(:df => fixture(name))
          described_class.mounts.to_h { |mount| [mount.path, mount.available_bytes] }
        end

        linux = available.call('df_kP_linux.txt')
        expect(linux.values_at('/', '/srv/data', '/dev')).to eq([30_957_764_608, 156_369_158_144, 499_712])

        macos = available.call('df_kP_macos.txt')
        expect(macos.values_at('/Volumes/Time Machine', '/dev')).to eq([666_999_930_880, 0])

        network = available.call('df_kP_network.txt')
        expect(network.values_at('/mnt/net', '/')).to eq([nil, 295_163_174_912])

        nonascii = available.call('df_kP_linux_nonascii.txt')
        expect(nonascii['/mnt/café']).to eq(20_401_094_656)
      end

      # A Windows volume states the space it still holds beside its size, and a drive with no volume behind it states
      # neither. A row in the older two-field shape from a host whose query was not read answers no available space,
      # so nothing that parsed before is lost.
      it 'answers the space Windows states as remaining on each drive' do
        present(:unix => false, :volumes => fixture('volumes_windows_free.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.available_bytes] })
          .to eq([['C:', 21_474_836_480], ['D:', 0], ['M:', nil]])
      end

      it 'answers no available space for the two-field Windows rows it read before' do
        %w[volumes_windows.txt volumes_windows_shapes.txt volumes_windows_mapped.txt].each do |name|
          present(:unix => false, :volumes => fixture(name))

          expect(described_class.mounts.map(&:available_bytes)).to all(be_nil)
        end
      end

      it 'reads the Windows volumes as a drive letter and a root path in bytes' do
        adapter = present(:unix => false, :volumes => fixture('volumes_windows.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.path, mount.size_bytes] })
          .to eq([['C:', 'C:/', 53_687_091_200], ['D:', 'D:/', 0]])
        expect(adapter.asked).not_to include(:df)
      end

      # A mount point named in the user's own alphabet is a path like any other. Under `LANG=C` the table arrives
      # tagged US-ASCII, and matching it raised ArgumentError before a single row was read.
      it 'reads a non-ASCII mount point without raising, whatever encoding the table arrives in' do
        table = fixture('df_kP_linux_nonascii.txt')

        [Encoding::UTF_8, Encoding::US_ASCII, Encoding::BINARY].each do |encoding|
          present(:df => table.dup.force_encoding(encoding))

          expect(described_class.mounts.map(&:path)).to include('/mnt/café')
        end
      end

      # A path whose bytes are not UTF-8 cannot be answered as UTF-8, and handing one out raises when a caller prints
      # it, so the undecodable bytes are replaced rather than passed on.
      it 'answers a path whose bytes are not UTF-8 with the undecodable bytes replaced' do
        present(:df => fixture('df_kP_linux_nonascii.txt'))

        paths = described_class.mounts.map(&:path)
        undecodable = paths.find { |path| path.start_with?('/mnt/caf') && path != '/mnt/café' }

        expect(paths).to all(be_valid_encoding)
        expect(undecodable).to include("\uFFFD")
      end

      # A name holding the four characters `\xe9` is a name, not an escape: `df` prints the bytes the host keeps, so a
      # directory called `/mnt/x\xe9` answers as that text. Reading it as a byte answers a path that does not exist,
      # which is what a decoder added for a misread of the mount table did until this example existed.
      it 'answers a name that holds the text of an escape as the text it is' do
        present(:df => "Filesystem 1024-blocks Used Available Capacity Mounted on\n" \
                       "/dev/sda1 31457280 10485760 20971520 34% /mnt/x\\xe9\n")

        expect(described_class.mounts.map(&:path)).to include('/mnt/x\\xe9')
      end

      # Real PowerShell output ends its lines with CRLF, a drive with no volume behind it prints an empty size column,
      # and the table ends with a blank line. The drive is still mounted, so it is answered with no size; the blank
      # line is not a drive at all.
      it 'reads CRLF output, answers no size for a drive that states none, and ignores the blank line' do
        present(:unix => false, :volumes => fixture('volumes_windows_shapes.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.path, mount.size_bytes] })
          .to eq([['C:', 'C:/', 53_687_091_200], ['D:', 'D:/', nil], ['E:', 'E:/', 21_474_836_480]])
      end

      # A drive substituted for a directory and one mapped to a network share are mounted like any other, and neither
      # has a volume behind its letter to state a size. The volume manager lists only the drives holding a volume, so
      # its table answered neither of them and a caller saw two drives where the host has four.
      it 'keeps a substituted and a mapped drive, and answers no size for each' do
        present(:unix => false, :volumes => fixture('volumes_windows_mapped.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.path, mount.size_bytes] })
          .to eq([['C:', 'C:/', 53_687_091_200], ['M:', 'M:/', nil], ['S:', 'S:/', nil]])
      end

      # The drive list is the one Windows keeps for every drive it has, substituted and mapped included, and the
      # volumes are asked beside it for the size a drive's volume states. One interpreter answers both.
      it 'asks the drive list, and the volumes beside it for a size, in one query' do
        statements = []

        allow(System::Helpers::Child).to receive(:run) do |*command, **_options|
          statements << command.last
          "C|53687091200\r\n"
        end

        System::Filesystem::Adapter.new.volumes

        expect(statements.length).to eq(1)
        expect(statements.first).to include('Win32_LogicalDisk')
        expect(statements.first).to include('Get-Volume')
      end

      # This query starts a shell interpreter, the heaviest child this library starts, so the deadline it is given is
      # `spec/system/powershell_spec.rb`'s to hold rather than this file's: there is one deadline for every Windows
      # query, and it is decided where the interpreter is named.

      # A UNIX host has no volumes to fall back on: an unreadable `df` is nil, not another platform's tool.
      it 'does not fall through to the Windows volumes on a unix host' do
        adapter = present(:unix => true, :volumes => fixture('volumes_windows.txt'))

        expect(described_class.mounts).to be_nil
        expect(adapter.asked).not_to include(:volumes)
      end

      # An empty list would say nothing is mounted, which is not what a failed read means.
      it 'answers nil when the platform tool cannot be read' do
        present

        expect(described_class.mounts).to be_nil
      end

      # `df -P` writes its header line and a line for each filesystem, so a table that holds no row comes from a tool
      # that did not answer, and an empty list is that failed read wearing the answer's clothes.
      it 'answers nil when df printed nothing' do
        present(:df => '')

        expect(described_class.mounts).to be_nil
      end

      # The header a `df` that ran leaves behind is not a row: a table of nothing but the header states no filesystem,
      # and the header itself is dropped before the rows are counted.
      it 'answers nil when df printed only its header' do
        present(:df => "Filesystem 1024-blocks Used Available Capacity Mounted on\n")

        expect(described_class.mounts).to be_nil
      end

      # `df` exits non-zero when it can read the table but not every filesystem in it, naming the one it could not read
      # on stderr and printing the rows of the ones it could. Those rows are facts this host stated, so they are
      # answered: refusing the table would cost a host with one stale network mount every mount it has, and the row
      # that is missing is missing rather than invented, since no tool stated its device or its size.
      it 'answers the rows a table holds when it is missing the filesystem df could not read' do
        present(:df => "Filesystem 1024-blocks Used Available Capacity Mounted on\n" \
                       "/dev/sda1 31457280 1225088 30232192 4% /\n" \
                       "none 492 4 488 1% /dev\n")

        mounts = described_class.mounts

        expect(mounts.map(&:device)).to eq(['/dev/sda1', 'none'])
        expect(mounts.map(&:path)).to eq(['/', '/dev'])
      end

      # The Windows query prints a line for every drive, so a query that printed none is the interpreter failing to
      # answer rather than a host with nothing mounted, which no Windows host is.
      it 'answers nil when the Windows volume query printed nothing' do
        present(:unix => false, :volumes => '')

        expect(described_class.mounts).to be_nil
      end

      # A volume query that names only some of the host's drives is answered by the drives it names, which is the rule
      # the mount table follows too: the drive that is missing from the table is missing rather than invented, and
      # refusing the table would cost a host that lost one drive every mount it still has.
      it 'answers the drives a volume table names when it names only some of them' do
        present(:unix => false, :volumes => "C|53687091200\r\nE|21474836480\r\n")

        expect(described_class.mounts.map { |mount| [mount.device, mount.path] }).to eq([['C:', 'C:/'], ['E:', 'E:/']])
      end
    end

    # The other start an interpreter offers, fed a run rather than a string: an embedded build has no `Process.spawn`,
    # so a shell runs the tool and folds its error stream into the one stream that start can read. Each fault the
    # fixtures above feed the parse is fed the start here, because a known-fault test of a parse says nothing about the
    # start that fills it.
    context 'when the table arrives through the start an embedded build has' do
      after { described_class.adapter = described_class::Adapter.new }

      # The bytes a shell's child wrote, read the way that interpreter reads them.
      def shell_table(script)
        System::Helpers::Child.send(:popen_capture, {}, ['sh', '-c', script], 10)
      end

      def present_with(table)
        described_class.adapter = HostFixtureAdapter.new(:df => table)
      end

      # A tool that printed nothing is a read that failed, and an empty list would say the host has nothing mounted.
      it 'answers nil when the tool printed nothing' do
        skip 'only a POSIX host has the shell these examples run' unless System::OS.unix?

        present_with(shell_table(':'))

        expect(described_class.mounts).to be_nil
      end

      # `df -kP` exits non-zero when it could not read one filesystem, printing the rows it could read and naming the
      # one it could not on the error stream. This start folds that stream in, and the line is dropped where the rows
      # are not: no row states that device or that mount point.
      it 'answers the rows it could read beside the line naming the filesystem it could not' do
        skip 'only a POSIX host has the shell these examples run' unless System::OS.unix?

        header = 'Filesystem 1024-blocks Used Available Capacity Mounted on'
        row = '/dev/sda1 31457280 1225088 30232192 4% /'
        unreadable = "printf 'df: /mnt/old: Stale file handle\\n' >&2; exit 1"
        answer = shell_table(%(printf '%s\\n' "#{header}" "#{row}"; #{unreadable}))

        # The line naming the filesystem it could not read is in the answer this start reads, which is what folding the
        # error stream means: this route has one stream, and a row is what the parse finds in it.
        expect(answer).to include('Stale file handle')
        present_with(answer)

        expect(described_class.mounts.map { |mount| [mount.device, mount.path] }).to eq([['/dev/sda1', '/']])
      end

      # The reason a start like this answers nil is in the module: a tool this host does not have is a fact the host did
      # not state, so the table holds no row and the answer is nil rather than a guessed list.
      it 'answers nil when the tool cannot be started at all, rather than a list it never read' do
        skip 'only a POSIX host has the shell these examples run' unless System::OS.unix?

        present_with(shell_table('exec /nonexistent/df -kP'))

        expect(described_class.mounts).to be_nil
      end
    end
  end

  # A caller asking "is there room here?" asks about one path, not about every mount: `df -kP <path>` prints its header
  # and the one row of the filesystem that path is on.
  describe '.usage' do
    # The row `df -kP` prints for a path, as GNU df writes it on Linux.
    def lone_row
      "Filesystem 1024-blocks Used Available Capacity Mounted on\n" \
        "/dev/sdb1 156402816 3698560 152704256 3% /srv/data\n"
    end

    after { described_class.adapter = described_class::Adapter.new }

    def present(answers = {})
      described_class.adapter = HostFixtureAdapter.new(answers)
    end

    it 'answers the mount that holds a path, with its available space' do
      present(:df => lone_row)

      usage = described_class.usage(Dir.pwd)

      expect(usage).to be_a(System::Filesystem::Mount)
      expect(usage.device).to eq('/dev/sdb1')
      expect(usage.path).to eq('/srv/data')
      expect(usage.size_bytes).to eq(160_156_483_584)
      expect(usage.available_bytes).to eq(156_369_158_144)
    end

    # The path is expanded before it is handed to a tool, so a relative path is asked about as the absolute one it
    # names, and a path that starts with a dash is never read as an option.
    it 'asks df about the expanded path and nothing else' do
      adapter = present(:df => lone_row)

      described_class.usage('spec/../spec')

      expect(adapter.calls).to eq([[:df, [File.expand_path('spec/../spec')]]])
    end

    # A path that does not exist is the caller's mistake rather than a fact the host cannot state, and it raises
    # before a child starts, as `File.stat` does.
    it 'raises Errno::ENOENT for a path that does not exist, before starting a child' do
      adapter = present(:df => lone_row)

      expect { described_class.usage('/no/such/path') }.to raise_error(Errno::ENOENT)
      expect(adapter.asked).to be_empty
    end

    # A tool that printed only its header, or nothing at all, stated no row for the path, and a row that was never
    # stated is not invented.
    it 'answers nil where df states no row' do
      [lone_row.lines.first, nil].each do |table|
        present(:df => table)

        expect(described_class.usage(Dir.pwd)).to be_nil
      end
    end

    # Windows names a volume by its drive letter, so the row for a path is the row of its drive.
    it 'answers the drive a Windows path is on' do
      present(:unix => false, :volumes => "C|53687091200|21474836480\r\nD|0|0\r\n")

      usage = described_class.usage('C:/Users/x')

      expect(usage.device).to eq('C:')
      expect(usage.path).to eq('C:/')
      expect(usage.size_bytes).to eq(53_687_091_200)
      expect(usage.available_bytes).to eq(21_474_836_480)
    end

    # A UNC path names a server and a share, and no drive letter holds it.
    it 'answers nil for a path with no drive letter on Windows' do
      present(:unix => false, :volumes => "C|53687091200|21474836480\r\n")

      expect(described_class.usage('//server/share/x')).to be_nil
    end

    # Free space moves, so the answer is not kept: two calls read two tables and answer the figures each stated.
    it 'reads the space afresh on every call' do
      adapter = present(:df => lone_row)

      first = described_class.usage(Dir.pwd)
      adapter[:df] = "Filesystem 1024-blocks Used Available Capacity Mounted on\n" \
                     "/dev/sdb1 156402816 3698560 100000000 3% /srv/data\n"
      second = described_class.usage(Dir.pwd)

      expect([first.available_bytes, second.available_bytes]).to eq([156_369_158_144, 102_400_000_000])
    end
  end
end
