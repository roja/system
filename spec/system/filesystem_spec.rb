# frozen_string_literal: true

require 'spec_helper'

# The recorded answers live in spec/fixtures/filesystem: `df_kP_linux.txt` holds rows in the shape `df -kP` prints on
# Linux, `df_kP_macos.txt` the shape it prints on macOS, including the `map auto_home` device and a mount point with a
# space in it, and `volumes_windows.txt` the drive letter and size the Windows volume class reports.
RSpec.describe System::Filesystem do
  def fixture(name)
    Pathname.new(__dir__).join('..', 'fixtures', 'filesystem', name).read
  end

  describe '.mounts' do
    # Every caller wants the list first, so on the host the suite runs on it has to be a list of mounts with a size.
    it 'reports the mount points of this host with their devices and sizes' do
      mounts = described_class.mounts

      expect(mounts).to_not be_empty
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
      it 'reads the Windows volumes as a drive letter and a root path in bytes' do
        adapter = present(:unix => false, :volumes => fixture('volumes_windows.txt'))

        expect(described_class.mounts.map { |mount| [mount.device, mount.path, mount.size_bytes] })
          .to eq([['C:', 'C:/', 53_687_091_200], ['D:', 'D:/', 0]])
        expect(adapter.asked).to_not include(:df)
      end

      # An empty list would say nothing is mounted, which is not what a failed read means.
      it 'answers nil when the platform tool cannot be read' do
        present

        expect(described_class.mounts).to be_nil
      end
    end
  end
end
