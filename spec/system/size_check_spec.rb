# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# Claim 3 is two figures a caller can read in the README and check against the gem: what it takes installed, and the
# size of the file RubyGems serves. The step that produced them was done by hand and got them wrong twice, so it is a
# check now, and a check is worth what the faults it refuses are worth. These examples hand it a README stating another
# tree's size, a `.gem` figure that is not the file's, a README that states nothing at all, and a figure that would pass
# a floor but is not the nearest whole KiB, which is the reading the card of 8 Dec and the measurement entry differed
# on: 87,666 bytes was written as 86 in one place and 87 in the other.
RSpec.describe 'the size check' do
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check in this tree, run against a tree of the example's choosing: its own, or a fixture holding a known fault.
  def check(root: nil)
    arguments = [repository.join('script', 'size_check.rb').to_s]
    arguments += ['--root', root.to_s] unless root.nil?

    Open3.capture2e(RbConfig.ruby, *arguments)
  end

  # A tree with one library file of the size the example chooses, and a README stating the figure the example's fault
  # names. The file is a comment of that length, so the tree builds without being a library anyone has to read.
  def fixture(into, readme:, bytes:)
    FileUtils.mkdir_p(into.join('lib'))
    into.join('lib', 'one.rb').write("# #{'x' * (bytes - 3)}\n")
    into.join('one.gemspec').write(<<~SPEC)
      Gem::Specification.new do |s|
        s.name = 'size-check-fixture'
        s.version = '1.0.0'
        s.summary = 'a tree for the size check to read'
        s.authors = ['an example']
        s.files = ['lib/one.rb']
        s.license = 'MIT'
      end
    SPEC
    into.join('README.md').write(readme)
    into
  end

  it 'passes on this tree, stating the figures it measured rather than the ones it was told' do
    output, status = check

    expect(status).to be_success, output
    expect(output).to match(/^ok: it unpacks to \d+ KiB, which is the figure the README states$/)
    expect(output).to match(/^ok: its \.gem is \d+ KiB, which is the figure the README states$/)
  end

  it 'refuses a README whose installed figure is not the gem it builds, naming both numbers' do
    Dir.mktmpdir('system-size') do |temporary|
      root = fixture(Pathname.new(temporary), :bytes => 1600,
                                              :readme => "The gem unpacks to 1 KiB and its `.gem` is 99 KiB.\n")
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output).to include('refused: the installed size')
      expect(output).to include('the README states 1 KiB', 'it unpacks to 2 KiB')
    end
  end

  it 'refuses a `.gem` figure that is not the file, even where the installed figure is right' do
    Dir.mktmpdir('system-size') do |temporary|
      # 1,600 bytes is 2 KiB to the nearest whole one, so the statement about the install holds and only the one about
      # the file can refuse: a check that read one figure and reported both would pass this.
      root = fixture(Pathname.new(temporary), :bytes => 1600,
                                              :readme => "The gem unpacks to 2 KiB and its `.gem` is 99 KiB.\n")
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output).not_to include('refused: the installed size')
      expect(output).to include('refused: the .gem size')
      expect(output).to include('the README states 99 KiB')
    end
  end

  it 'refuses a README that states no figure, so dropping the sentence cannot pass by silence' do
    Dir.mktmpdir('system-size') do |temporary|
      root = fixture(Pathname.new(temporary), :bytes => 1600, :readme => "The gem is small, and does a lot.\n")
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output).to include('refused: the README states no size')
    end
  end

  it 'reads the figure in whole KiB rounded to the nearest, which is the reading that was in doubt' do
    Dir.mktmpdir('system-size') do |temporary|
      # One tree, 1,600 bytes, which is 1.56 KiB: a floor calls it 1 and the nearest whole one calls it 2, and the
      # README's figure has to be the one this check says it is.
      floored = fixture(Pathname.new(temporary).join('floored'), :bytes => 1600,
                                                                 :readme => "- **light**: 1 KiB installed.\n")
      nearest = fixture(Pathname.new(temporary).join('nearest'), :bytes => 1600,
                                                                 :readme => "- **light**: 2 KiB installed.\n")

      refused, status = check(:root => floored)
      expect(status).not_to be_success
      expect(refused).to include('the README states 1 KiB', 'it unpacks to 2 KiB')

      accepted, status = check(:root => nearest)
      expect(status).to be_success, accepted
      expect(accepted).to include('ok: it unpacks to 2 KiB')
    end
  end
end
