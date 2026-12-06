# frozen_string_literal: true

require 'system'

class System
  # The filesystems the current host has mounted.
  #
  # `df -P` states each filesystem on one line, with its device, its mount point and its size in 1024-byte blocks,
  # and is the one table that carries all three on both Linux and macOS. Windows names a volume by its drive letter
  # and states its size in bytes. A host whose table cannot be read answers nil, because an empty list would say
  # nothing is mounted, which is not what a failed read means.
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
      # @since 1.0.0
      def mounts
        adapter.unix? ? from_df : from_volumes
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
        name = bytes.dup.force_encoding(Encoding::UTF_8)

        name.valid_encoding? ? name : name.scrub
      end

      # The Windows rows are a drive letter and a size, separated by the bar the adapter prints between them.
      def from_volumes
        adapter.volumes&.lines&.filter_map { |line| mount_of_volume(line) }
      end

      def mount_of_volume(line)
        letter, size = line.strip.split('|')

        Mount.new(:device => "#{letter}:", :path => "#{letter}:/", :size_bytes => size.to_i) if size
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

      # Each Windows volume with a drive letter, as a letter and a size in bytes on one line. The volume manager lists
      # the drives that hold a volume, so a drive substituted for a directory or mapped to a network share is not among
      # them, where a UNIX mount table would carry it.
      #
      # @return [String, nil]
      def volumes
        query = 'Get-Volume | Where-Object DriveLetter | ' \
                'ForEach-Object { "$($_.DriveLetter)|$($_.Size)" }'

        Helpers::Child.run(*Helpers::Powershell.query(query))
      end

      # Whether this host has `df`, which Windows does not.
      def unix?
        System::OS.unix?
      end
    end
  end
end
