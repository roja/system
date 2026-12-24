# frozen_string_literal: true

require 'system'

class System
  # The filesystems the current host has mounted and can state a size for.
  #
  # `df -P` states each filesystem on one line, with its device, its mount point and its size in 1024-byte blocks,
  # and is the one table that carries all three on both Linux and macOS. Windows names a drive by its letter, and
  # states its volume's size in bytes where there is a volume behind the letter. A host whose table cannot be read
  # answers nil, because an empty list would say nothing is mounted, which is not what a failed read means.
  #
  # A filesystem the kernel gives no blocks is not in that table and is not answered here: a `proc`, `sysfs`,
  # `devpts`, `mqueue` or `cgroup` mount states no size. A caller who needs every mount the kernel holds reads
  # `/proc/self/mounts` on Linux or `mount` elsewhere, and gets no size there for those.
  #
  # A tool that can read the table but not every filesystem in it prints the rows it read all the same, and exits
  # non-zero with the one it could not read named on the error stream. Those rows are facts about this host, so a table
  # that is missing a filesystem is answered as the rows it holds: refusing it would answer nothing for a host that has
  # all but one of its mounts, because one of them is on a server that is gone. The missing filesystem is left out
  # rather than invented, since no tool stated its device or its size.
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

      # Every filesystem of this host that states a size, which is each one `df` lists.
      #
      # @return [Array<Filesystem::Mount>, nil] nil when the platform tool cannot be read.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 1.0.0
      def mounts
        stated(adapter.unix? ? from_df : from_volumes)
      end

      # The mount that holds a path, with the space still available there, read from the platform's own answer for that
      # one path: `df -kP` states the row for the filesystem a path is on, and Windows names the volume behind the
      # drive letter. The path is expanded first, so a relative one is asked about as the absolute path it names and
      # never starts with a dash that a tool would read as an option.
      #
      # It is read afresh on every call, because free space moves: this starts a child on every call on a UNIX host and
      # runs a PowerShell query on Windows, so it costs milliseconds rather than the sub-microsecond of a kept answer.
      #
      # A path that does not exist on a UNIX host is the caller's mistake rather than a fact the host cannot state, and
      # it raises before any child starts, as `File.stat` does. Windows states the space of a volume rather than of a
      # path, so its row is answered for the drive a path names whether or not the path itself exists, and a path
      # naming no drive answers nil. A host that cannot answer, because it has no `df` or prints a row that does not
      # parse, answers nil, as {.mounts} does when it cannot read a table.
      #
      # @param path [String] the path whose filesystem to answer.
      # @return [Filesystem::Mount, nil] nil when the host cannot state the row for the path.
      # @raise [Errno::ENOENT] when no such path exists on a UNIX host.
      # @raise [Helpers::Child::TimedOut] when a tool it runs overruns the deadline it was given.
      # @since 2.1.0
      def usage(path)
        return usage_from_volumes(path) unless adapter.unix?

        expanded = File.expand_path(path)
        raise Errno::ENOENT, path unless File.exist?(expanded)

        usage_from_df(expanded)
      end

      # A `df -P` line is the device, three numbers, the capacity and the mount point, in that order. Both the device
      # and the mount point can hold a space (`map auto_home`, `/Volumes/Time Machine`), so the line is matched from
      # its numeric columns outwards and the two names keep their spaces. A filesystem that cannot state a size prints
      # a dash in place of each number, and the row is still a mount.
      DF_LINE = /\A(?<device>.+)\s+(?<blocks>\d+|-)\s+(?<used>\d+|-)\s+(?<available>\d+|-)\s+(?:\d+%|-)\s+(?<path>.+)\z/

      private

      def from_df
        table = adapter.df
        return unless table

        rows_of_df(table)
      end

      # The rows a `df` table holds, which is every line that parses as one: the header states no row and is dropped by
      # the parse, as is any line a failed read leaves behind.
      def rows_of_df(table)
        # The table is read as bytes: a path is whatever bytes the host keeps for it, and the process's encoding need
        # not be the one they are in. Under `LANG=C` a mount point a user named in their own alphabet arrives as
        # US-ASCII-tagged bytes, and matching that raises ArgumentError before any row is read.
        Helpers::Text.binary(table).lines.filter_map { |line| mount_of_df(line.chomp) }
      end

      # The one row `df -kP` states for a path: it prints its header and the row of the filesystem that path is on, so
      # the first row that parses is the answer, and a table holding none is a host that could not state it.
      def usage_from_df(path)
        table = adapter.df(path)
        return unless table

        rows_of_df(table).first
      end

      # The row of the drive a Windows path is on. A drive substituted for a directory is answered from the drive list
      # too, and a UNC path names a server and a share rather than a drive, so it has no row here. The path is expanded
      # first where that keeps its drive, and read as the caller wrote it where it does not, because a POSIX host
      # expands a Windows path into one of its own and loses the letter.
      def usage_from_volumes(path)
        letter = drive_letter(File.expand_path(path)) || drive_letter(path)
        return unless letter

        from_volumes&.find { |mount| mount.device.casecmp?("#{letter}:") }
      end

      # The drive letter a path starts with, or nil where it names no drive.
      def drive_letter(path)
        path[/\A(?<letter>[A-Za-z]):/, :letter]
      end

      def mount_of_df(line)
        match = DF_LINE.match(line)
        return unless match

        Mount.new(:device => name(match[:device].strip), :path => name(match[:path]),
                  :size_bytes => blocks(match[:blocks]), :available_bytes => blocks(match[:available]))
      end

      # A figure a row states in 1024-byte blocks, in bytes, or nil where the filesystem cannot state one.
      def blocks(value)
        value.to_i * 1024 unless value == '-'
      end

      # The bytes of a name as a String a caller can use: UTF-8 where they are UTF-8, and with the undecodable bytes
      # replaced where they are not, so a name is never handed out in an encoding that raises when it is printed.
      def name(bytes)
        return bytes.dup unless defined?(Encoding)

        name = bytes.dup.force_encoding(Encoding::UTF_8)

        name.valid_encoding? ? name : name.scrub
      end

      # The Windows rows are a drive letter and a size, separated by the bar the adapter prints between them.
      def from_volumes
        adapter.volumes&.lines&.filter_map { |line| mount_of_volume(line) }
      end

      # The mounts a table states, or nil where it states none: a tool that answered writes a line for each filesystem,
      # so a table holding no row is a tool that did not answer, and a table holding some rows is answered as those
      # rows even where the tool could not read every filesystem in it.
      def stated(mounts)
        mounts unless mounts.nil? || mounts.empty?
      end

      # A drive is a letter, the size of the volume behind it and the space that volume still holds, in the order the
      # adapter prints them. A drive substituted for a directory or mapped to a network share has no volume behind its
      # letter and prints an empty column; it is still mounted, so it is answered with no size and no available space
      # rather than dropped. A blank line is not a drive.
      def mount_of_volume(line)
        letter, size, available = line.strip.split('|', 3)
        return if letter.nil? || letter.empty?

        Mount.new(:device => "#{letter}:", :path => "#{letter}:/", :size_bytes => figure(size),
                  :available_bytes => figure(available))
      end

      # A figure a Windows row states, or nil where its column is empty or not a number.
      def figure(value)
        value.to_i if value.to_s.match?(/\A\d+\z/)
      end
    end

    # One mounted filesystem: the device it came from, where it is mounted, how large it is and how much of it a
    # process may still write.
    #
    # @since 1.0.0
    class Mount
      # @param [#to_h] attributes
      # @option attributes [#to_s] :device The device, volume or server the filesystem came from.
      # @option attributes [#to_s] :path Where the filesystem is mounted.
      # @option attributes [#to_i] :size_bytes The size of the filesystem in bytes.
      # @option attributes [#to_i] :available_bytes The space an unprivileged process may still write, in bytes.
      # @since 1.0.0
      def initialize(attributes = {})
        attributes = attributes.to_h

        @device = attributes[:device]
        @path = attributes[:path]
        @size_bytes = attributes[:size_bytes]
        @available_bytes = attributes[:available_bytes]
      end

      # @return [#to_s] The device, volume or server the filesystem came from.
      attr_reader :device

      # @return [#to_s] Where the filesystem is mounted.
      attr_reader :path

      # @return [Integer, nil] The size of the filesystem in bytes, or nil where the filesystem does not state one.
      attr_reader :size_bytes

      # The space an unprivileged process may still write, which is what `df` states as available rather than its free
      # count: most filesystems keep a reserve for root, and a caller deciding whether a write fits needs the figure it
      # may use. It is read when asked, like the rest of the table, because free space moves.
      #
      # @return [Integer, nil] The available space in bytes, or nil where the filesystem does not state one.
      # @since 2.1.0
      attr_reader :available_bytes
    end

    # The mount tables the current host keeps, one method per platform. The default reads the real host; a spec
    # replaces it with one whose answers it chooses, so every platform path is exercised on every runner.
    #
    # A source answers nil rather than raising when this host cannot provide it.
    #
    # @since 1.0.0
    class Adapter
      # The POSIX output `df` prints with `-P`: one filesystem on each line, its size in 1024-byte blocks. Given a path,
      # it states its header and the one row of the filesystem that path is on, which is the row a caller asking about
      # a path reads.
      #
      # @param path [String, nil] the path to state a row for, or nil for the whole table.
      # @return [String, nil]
      def df(path = nil)
        return Helpers::Child.run_bytes('df', '-kP') if path.nil?

        Helpers::Child.run_bytes('df', '-kP', path)
      end

      # Each drive Windows has, as a letter, a size in bytes and the space remaining in bytes on one line, from one
      # interpreter. The drive list is the one that carries every drive the host has, a drive substituted for a
      # directory and one mapped to a network share among them, where the volume manager lists only the drives that
      # hold a volume. The size and the remaining space come from the volume behind a letter where there is one,
      # because those two kinds of drive state neither there, so a drive with no volume behind it prints two empty
      # columns rather than being left out.
      #
      # @return [String, nil]
      def volumes
        query = <<~POWERSHELL
          $sizes = @{}
          $free = @{}
          Get-Volume | Where-Object DriveLetter | ForEach-Object {
            $sizes["$($_.DriveLetter)"] = $_.Size
            $free["$($_.DriveLetter)"] = $_.SizeRemaining
          }
          Get-CimInstance Win32_LogicalDisk | ForEach-Object {
            $letter = $_.DeviceID.Substring(0, 1)
            $size = if ($sizes.ContainsKey($letter)) { $sizes[$letter] } else { $_.Size }
            $remaining = if ($free.ContainsKey($letter)) { $free[$letter] } else { $_.FreeSpace }
            "$letter|$size|$remaining"
          }
        POWERSHELL

        Helpers::Powershell.run(query)
      end

      # Whether this host has `df`, which Windows does not.
      def unix?
        System::OS.unix?
      end
    end
  end
end
