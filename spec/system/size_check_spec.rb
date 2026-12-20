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
# on: 87,666 bytes was written as 86 in one place and 87 in the other. They also hand it the trees it cannot use, which
# held no example at all: one holding two gemspecs or none, one whose gemspec will not build, a repository with nothing
# committed to archive, and a tree with no README. Four of those five refusals were already the sentence a lane reads,
# and nothing was holding them.
RSpec.describe 'the size check', :slow do
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check in this tree, run against a tree of the example's choosing: its own, or a fixture holding a known fault.
  def check(root: nil)
    arguments = [repository.join('script', 'size_check.rb').to_s]
    arguments += ['--root', root.to_s] unless root.nil?

    Open3.capture2e(RbConfig.ruby, *arguments)
  end

  # A tree with one library file of the size the example chooses, in as many comment lines as it asks for, and a README
  # stating the figure the example's fault names. The file is comments of that length, so the tree builds without being
  # a library anyone has to read; the number of lines is what lets a fault turn on line endings. Both are written as
  # bytes, because a text write on Windows turns every newline into two and the sizes here are the example's own.
  def fixture(into, readme:, bytes:, lines: 1)
    FileUtils.mkdir_p(into.join('lib'))
    into.join('lib', 'one.rb').binwrite("# #{'x' * ((bytes / lines) - 3)}\n" * lines)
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
    into.join('README.md').binwrite(readme)
    into
  end

  # Whether this host has a git command, which is what makes a fixture into a repository. The Alpine and FreeBSD jobs
  # run this suite on a host without one, where the check reads the tree as it stands.
  def git?
    _output, status = Open3.capture2e('git', '--version')

    status.success?
  rescue SystemCallError
    false
  end

  # The fixture as a repository holds it, which is the tree a release builds from: the files as written, committed. The
  # conversion is on rather than off, because that is the Windows jobs' setting and it converts what `git archive`
  # writes as well as what a checkout holds; the check pins it off, so this fixture is where that is proved.
  def committed(root)
    [%w[init --quiet], %w[config core.autocrlf true], %w[add --all],
     ['-c', 'user.name=an example', '-c', 'user.email=example@example.invalid', '-c', 'commit.gpgsign=false',
      'commit', '--quiet', '-m', 'a tree for the size check']].each do |arguments|
      output, status = Open3.capture2e('git', *arguments, :chdir => root.to_s)
      raise "git #{arguments.join(' ')} failed in #{root}: #{output}" unless status.success?
    end
  end

  it 'passes on this tree, stating the figure it measured rather than the one it was told' do
    output, status = check

    expect(status).to be_success, output
    expect(output).to match(/^ok: it unpacks to \d+ KiB, which is the figure the README states$/)
    # The README states no size for the served file, so there is nothing to hold that figure against and the check
    # leaves it out rather than passing it: a line here would claim a reading the README does not ask for.
    expect(output).not_to include('its .gem is')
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

  # The figure is about the file RubyGems serves, and that file is built from the repository. A checkout on a platform
  # that rewrites line endings holds other bytes: this is the Windows job's failure on the first run, reproduced, where
  # 1,500 committed bytes read as 1 KiB and the same file checked out as 1,560 bytes reads as 2.
  it 'measures the committed tree, not a working copy that rewrites line endings' do
    skip 'this host has no git command to make a repository with' unless git?

    Dir.mktmpdir('system-size') do |temporary|
      root = fixture(Pathname.new(temporary), :bytes => 1500, :lines => 60,
                                              :readme => "- **light**: 1 KiB installed.\n")
      committed(root)
      checked_out = root.join('lib', 'one.rb')
      checked_out.binwrite(checked_out.binread.gsub("\n", "\r\n"))

      output, status = check(:root => root)
      expect(status).to be_success, output
      expect(output).to include('ok: it unpacks to 1 KiB')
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

  # The tree to build is named by the one gemspec it holds. A tree holding two of them, or none, is a tree this check
  # cannot name, and with the guard weakened to a tree holding none the first gemspec is built and read as if it were
  # the tree the README is about.
  it 'refuses a tree holding two gemspecs, or none, rather than building one of them' do
    Dir.mktmpdir('system-size') do |temporary|
      two = fixture(Pathname.new(temporary).join('two'), :bytes => 1600, :readme => "- **light**: 2 KiB installed.\n")
      FileUtils.cp(two.join('one.gemspec'), two.join('two.gemspec'))
      none = fixture(Pathname.new(temporary).join('none'), :bytes => 1600, :readme => "- **light**: 2 KiB installed.\n")
      none.join('one.gemspec').delete

      { two => 'holds 2 gemspecs', none => 'holds 0 gemspecs' }.each do |root, states|
        output, status = check(:root => root)

        expect(status).not_to be_success
        expect(output).to include("refused: #{root} #{states}, so the tree to build cannot be named")
      end
    end
  end

  # The build is the one thing here that can fail for a reason this check does not control, and the refusal carries
  # what RubyGems said, so a lane reads the gemspec's own error rather than an Errno for a file nothing wrote.
  it 'refuses a tree whose gemspec will not build, naming the tree and what the build said' do
    Dir.mktmpdir('system-size') do |temporary|
      root = fixture(Pathname.new(temporary), :bytes => 1600, :readme => "- **light**: 2 KiB installed.\n")
      root.join('one.gemspec').write("Gem::Specification.new do |s|\n  s.name =\nend\n")
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output).to include('refused: the gem did not build in', root.to_s)
    end
  end

  # `git archive HEAD` is how the committed tree is read, and a repository with nothing committed has no HEAD to
  # archive: the refusal names the tree and carries git's own line.
  it 'refuses a repository with no commit, where the archive has nothing to read' do
    skip 'this host has no git command to make a repository with' unless git?

    Dir.mktmpdir('system-size') do |temporary|
      root = fixture(Pathname.new(temporary), :bytes => 1600, :readme => "- **light**: 2 KiB installed.\n")
      _output, status = Open3.capture2e('git', 'init', '--quiet', :chdir => root.to_s)
      expect(status).to be_success

      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output).to include('refused: the committed tree could not be read in', root.to_s)
    end
  end

  # A tree with nothing to read is the mistake a caller makes, and the refusal names the tree rather than the errno the
  # read raised: every other refusal here says what could not be done with which tree, and a reader should not have to
  # decode `rb_sysopen` to learn which one it was.
  it 'refuses a tree holding no README, naming the tree rather than the errno the read raised' do
    Dir.mktmpdir('system-size') do |temporary|
      root = fixture(Pathname.new(temporary), :bytes => 1600, :readme => "- **light**: 2 KiB installed.\n")
      root.join('README.md').delete
      output, status = check(:root => root)

      expect(status).not_to be_success
      expect(output.lines.grep(/\S/).length).to eq(1)
      expect(output).to include('refused:', root.to_s, 'holds no README')
      expect(output).not_to include('rb_sysopen')
    end
  end

  # This parser had no rescue at all, so a mistyped option reached the top of the file: a Ruby backtrace naming the
  # script's own line and exit 1, where the seven other scripts print one sentence and exit 2. A reader in CI cannot
  # tell a backtrace from a bug in the check.
  it 'refuses an option it does not know with one sentence rather than a backtrace' do
    script = repository.join('script', 'size_check.rb').to_s

    output, status = Open3.capture2e(RbConfig.ruby, script, '--bogus')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('size_check: invalid option: --bogus (--root DIR)')
    expect(output).not_to include('.rb:')
  end

  # And it read nothing that `parse!` left behind, so an argument nobody documents was dropped and the check answered
  # its default question with `ok`: the mistyped option in CI reads as the figure having been checked.
  it 'refuses an argument that is not one of its options, rather than answering ok' do
    script = repository.join('script', 'size_check.rb').to_s

    output, status = Open3.capture2e(RbConfig.ruby, script, '/nonexistent-arg')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('size_check: /nonexistent-arg is not an option (--root DIR)')
    expect(output).not_to include('ok: it unpacks')

    output, status = Open3.capture2e(RbConfig.ruby, script, '--help')

    expect(status).to be_success, output
    expect(output).to include('usage: ruby script/size_check.rb')
  end
end
