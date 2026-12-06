# frozen_string_literal: true

require 'system'

class System
  # The filesystems the current host has mounted.
  #
  # `df -P` states each filesystem on one line, with its device, its mount point and its size in 1024-byte blocks,
  # and is the one table that carries all three on both Linux and macOS. Windows names a drive by its letter, and
  # states its volume's size in bytes where there is a volume behind the letter. A host whose table cannot be read
  # answers nil, because an empty list would say nothing is mounted, which is not what a failed read means.
  #
  # @since 1.0.0
  module Filesystem
    class << self
      # The object that answers the mount table. Replace it to present another host, which is how every platform path
      # is exercised on every runner.
      #
      # @return [Filesystem::Adapter]
      # @since 1.0.0
      def adapter
        @adapter ||= Adapter.new
      end

      # Replace the mount table this module reads.
      #
      # @since 1.0.0
      attr_writer :adapter

      # Every mounted filesystem of this host.
      #
      # @return [Array<Filesystem::Mount>, nil] nil when the platform tool cannot be read.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def mounts
        adapter.unix? ? from_df : from_volumes
      end

      # A `df -P` line is the device, three numbers, the capacity and the mount point, in that order. Both the device
      # and the mount point can hold a space (`map auto_home`, `/Volumes/Time Machine`), so the line is matched from
      # its numeric columns outwards and the two names keep their spaces. A filesystem that cannot state a size prints
      # a dash in place of each number, and the row is still a mount.
      DF_LINE = /\A(?<device>.+)\s+(?<blocks>\d+|-)\s+(?<used>\d+|-)\s+(?<available>\d+|-)\s+(?:\d+%|-)\s+(?<path>.+)\z/

      # A byte GNU `df` writes as an escape rather than printing, so a name the tool's locale cannot write arrives
      # as the text `\xe9` and is decoded back to the byte it stands for: answering that text would name a path that
      # does not exist.
      #
      # Only a byte outside printable ASCII is decoded. Those are the only bytes a locale cannot write and so the only
      # ones the tool escapes, and leaving the rest alone keeps a name that holds the text `\x41` as the name it is.
      DF_ESCAPE = /\\x(\h{2})/

      private

      def from_df
        table = adapter.df
        return unless table

        # The table is read as bytes: a path is whatever bytes the host keeps for it, and the process's encoding need
        # not be the one they are in. Under `LANG=C` a mount point a user named in their own alphabet arrives as
        # US-ASCII-tagged bytes, and matching that raises ArgumentError before any row is read.
        table.dup.force_encoding(Encoding::BINARY).lines.filter_map { |line| mount_of_df(line.chomp) }
      end

      def mount_of_df(line)
        match = DF_LINE.match(line)
        return unless match

        Mount.new(:device => name(match[:device].strip), :path => name(match[:path]),
                  :size_bytes => blocks(match[:blocks]))
      end

      # The size a row states, in bytes, or nil where the filesystem cannot state one.
      def blocks(value)
        value.to_i * 1024 unless value == '-'
      end

      # The bytes of a name as a String a caller can use: UTF-8 where they are UTF-8, and with the undecodable bytes
      # replaced where they are not, so a name is never handed out in an encoding that raises when it is printed.
      def name(bytes)
        name = unescaped(bytes).force_encoding(Encoding::UTF_8)

        name.valid_encoding? ? name : name.scrub
      end

      def unescaped(bytes)
        bytes.gsub(DF_ESCAPE) do
          byte = Regexp.last_match(1).hex

          byte < 0x20 || byte >= 0x7f ? byte.chr : Regexp.last_match(0)
        end
      end

      # The Windows rows are a drive letter and a size, separated by the bar the adapter prints between them.
      def from_volumes
        adapter.volumes&.lines&.filter_map { |line| mount_of_volume(line) }
      end

      # A drive is a letter and the size of the volume behind it, in the order the adapter prints them. A drive
      # substituted for a directory or mapped to a network share has no volume behind its letter and prints an empty
      # column; it is still mounted, so it is answered with no size rather than dropped. A blank line is not a drive.
      def mount_of_volume(line)
        letter, size = line.strip.split('|', 2)
        return if letter.nil? || letter.empty?

        Mount.new(:device => "#{letter}:", :path => "#{letter}:/", :size_bytes => (size.to_i if size.match?(/\A\d+\z/)))
      end
    end

    # One mounted filesystem: the device it came from, where it is mounted and how large it is.
    #
    # @since 1.0.0
    class Mount
      # @param [#to_h] attributes
      # @option attributes [#to_s] :device The device, volume or server the filesystem came from.
      # @option attributes [#to_s] :path Where the filesystem is mounted.
      # @option attributes [#to_i] :size_bytes The size of the filesystem in bytes.
      # @since 1.0.0
      def initialize(attributes = {})
        attributes = attributes.to_h

        @device = attributes[:device]
        @path = attributes[:path]
        @size_bytes = attributes[:size_bytes]
      end

      # @return [#to_s] The device, volume or server the filesystem came from.
      attr_reader :device

      # @return [#to_s] Where the filesystem is mounted.
      attr_reader :path

      # @return [Integer, nil] The size of the filesystem in bytes, or nil where the filesystem does not state one.
      attr_reader :size_bytes
    end

    # The mount tables the current host keeps, one method per platform. The default reads the real host; a spec
    # replaces it with one whose answers it chooses, so every platform path is exercised on every runner.
    #
    # A source answers nil rather than raising when this host cannot provide it.
    #
    # @since 1.0.0
    class Adapter
      # The POSIX output `df` prints with `-P`: one filesystem on each line, its size in 1024-byte blocks.
      #
      # @return [String, nil]
      def df
        Helpers::Child.run_bytes('df', '-kP')
      end

      # Each drive Windows has, as a letter and a size in bytes on one line, from one interpreter. The drive list is
      # the one that carries every drive the host has, a drive substituted for a directory and one mapped to a network
      # share among them, where the volume manager lists only the drives that hold a volume. The size comes from the
      # volume behind a letter where there is one, because those two kinds of drive state none there, so a drive with
      # no volume behind it prints an empty column rather than being left out.
      #
      # @return [String, nil]
      def volumes
        query = <<~POWERSHELL
          $sizes = @{}
          Get-Volume | Where-Object DriveLetter | ForEach-Object { $sizes["$($_.DriveLetter)"] = $_.Size }
          Get-CimInstance Win32_LogicalDisk | ForEach-Object {
            $letter = $_.DeviceID.Substring(0, 1)
            $size = if ($sizes.ContainsKey($letter)) { $sizes[$letter] } else { $_.Size }
            "$letter|$size"
          }
        POWERSHELL

        Helpers::Child.run(*Helpers::Powershell.query(query))
      end

      # Whether this host has `df`, which Windows does not.
      def unix?
        System::OS.unix?
      end
    end
  end
end
