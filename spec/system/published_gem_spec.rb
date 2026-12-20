# frozen_string_literal: true

require 'spec_helper'
require 'digest'
require 'fileutils'
require 'open3'
require 'tmpdir'

# The promise a release makes is that one number describes one tree, and a caller meets that promise for the first time
# at RubyGems: the bytes served there, not the bytes this checkout has. The check below is what a release runs after
# publishing, so these examples feed it the faults it exists to catch rather than trusting it because it passes: a file
# whose digest is not the stated one, one whose size is not, a file that installs and states another version, and one
# that answers a figure the host does not.
RSpec.describe 'the published gem check', :slow do
  # The tree under test, whose own copy of the check is the one every example runs.
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check reads the file it is given, so an example can hand it a broken one without touching this checkout.
  # The check as a caller runs it, with the environment an example needs to present a tool the host would otherwise
  # answer for itself.
  def check(*arguments, env: {})
    Open3.capture2e(env, RbConfig.ruby, repository.join('script', 'published_gem.rb').to_s, *arguments)
  end

  # An `nproc` of the example's own, ahead of the real one on the PATH: a process narrowed with
  # `docker run --cpuset-cpus` or `taskset` reads its affinity mask from the plain call and the host's whole count
  # only with `--all`, so the two answers are what tells the check's reading from the pin it was started under.
  def present_nproc(directory, all:, affinity:)
    path = directory.join('nproc')
    path.write(<<~SCRIPT)
      #!/bin/sh
      case "$1" in
        --all) echo #{all} ;;
        *) echo #{affinity} ;;
      esac
    SCRIPT
    FileUtils.chmod(0o755, path)
    path
  end

  def version
    File.read(repository.join('lib', 'system', 'version.rb'))[/VERSION = '([^']+)'/, 1]
  end

  def digest_of(artefact)
    Digest::SHA256.file(artefact).hexdigest
  end

  # The gem command, run inside this interpreter: on Windows `gem` is a batch file, which a child of a JRuby process
  # cannot start, so RubyGems' own runner is asked the arguments instead of a command being looked up on the PATH.
  def gem(*arguments, directory:)
    Open3.capture2e(RbConfig.ruby, '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)', '--', *arguments,
                    :chdir => directory.to_s)
  end

  # A gem built from this tree, written outside it so no artefact lands in the checkout. That build is the file a
  # release serves, which is why the passing example reads it rather than a fixture.
  def build_tree(into)
    output, status = gem('build', 'system.gemspec', '--output', into.join('system.gem').to_s, :directory => repository)
    raise "gem build failed:\n#{output}" unless status.success?

    into.join('system.gem')
  end

  # A gem whose name and version are the example's, built around the source it writes, so the check can be shown a file
  # that installs cleanly and answers something other than what the release states.
  def build_fixture(into, version:, source:)
    FileUtils.mkdir_p(into.join('lib'))
    into.join('lib', 'system.rb').write(source)
    into.join('system.gemspec').write(<<~SPEC)
      Gem::Specification.new do |s|
        s.name = 'system'
        s.version = '#{version}'
        s.summary = 'a file for the published gem check to read'
        s.authors = ['an example']
        s.files = ['lib/system.rb']
        s.license = 'MIT'
      end
    SPEC

    output, status = gem('build', 'system.gemspec', :directory => into)
    raise "gem build failed:\n#{output}" unless status.success?

    into.join("system-#{version}.gem")
  end

  # A library that states the version its file carries, answers the count this host has, and names a system no host
  # reports: the name is then the only figure the check can refuse on, which is how the name comparison is shown to be
  # one rather than a line that answers `ok` beside any answer at all.
  def another_name(stated)
    <<~SOURCE
      module System
        VERSION = '#{stated}'
        module CPU
          def self.count
            #{System::CPU.count}
          end
        end
        module OS
          def self.name
            :nowhere
          end
        end
      end
    SOURCE
  end

  # A library that states the version its file carries and answers a count no host reports.
  def another_count(stated)
    <<~SOURCE
      module System
        VERSION = '#{stated}'
        module CPU
          def self.count
            0
          end
        end
        module OS
          def self.name
            :nowhere
          end
        end
      end
    SOURCE
  end

  it 'accepts the gem this tree builds, and says the version it publishes' do
    Dir.mktmpdir('system-published') do |temporary|
      artefact = build_tree(Pathname.new(temporary))
      output, status = check('--version', version, '--digest', digest_of(artefact),
                             '--bytes', artefact.size.to_s, '--gem-file', artefact.to_s)

      expect(status).to be_success, output
      expect(output).to include('ok: it installs outside a checkout, stating the version it publishes')
      expect(output).to include('ok: it answers the CPU count the host reports')
      expect(output).to include('ok: it answers the system the host reports')
      expect(output).to include("published: system #{version}")
    end
  end

  # The count the platform states about a host is every CPU installed, and `nproc` answers the affinity mask the
  # process was started under unless it is asked for all of them. A runner pinned to fewer CPUs is the one place the
  # two answers differ, so a check asking the plain question would agree with whatever pin it inherited and pass a
  # figure the host does not hold.
  it 'reads the count the host installed, where the affinity mask is narrower' do
    skip 'only a Linux host states its processors with nproc' unless RbConfig::CONFIG['host_os'].include?('linux')

    Dir.mktmpdir('system-published') do |temporary|
      directory = Pathname.new(temporary)
      artefact = build_tree(directory)
      present_nproc(directory, :all => System::CPU.count, :affinity => 1)
      output, status = check('--version', version, '--digest', digest_of(artefact),
                             '--bytes', artefact.size.to_s, '--gem-file', artefact.to_s,
                             :env => { 'PATH' => "#{directory}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}" })

      expect(status).to be_success, output
      expect(output).to include('ok: it answers the CPU count the host reports')
    end
  end

  it 'refuses a file whose digest is not the one the release states' do
    Dir.mktmpdir('system-published') do |temporary|
      artefact = build_fixture(Pathname.new(temporary), :version => '1.0.0', :source => another_count('1.0.0'))
      output, status = check('--version', '1.0.0', '--digest', '2' * 64,
                             '--bytes', artefact.size.to_s, '--gem-file', artefact.to_s)

      expect(status).not_to be_success
      expect(output).to include('refused: the file is the digest the release states')
      expect(output).to include(digest_of(artefact))
    end
  end

  it 'refuses a file whose size is not the one the release states' do
    Dir.mktmpdir('system-published') do |temporary|
      artefact = build_fixture(Pathname.new(temporary), :version => '1.0.0', :source => another_count('1.0.0'))
      output, status = check('--version', '1.0.0', '--digest', digest_of(artefact),
                             '--bytes', (artefact.size + 512).to_s, '--gem-file', artefact.to_s)

      expect(status).not_to be_success
      expect(output).to include('refused: the file is the size the release states')
      expect(output).to include("#{artefact.size} bytes")
    end
  end

  it 'refuses a file served under one version that states another' do
    Dir.mktmpdir('system-published') do |temporary|
      artefact = build_fixture(Pathname.new(temporary), :version => '9.9.9', :source => another_count('9.9.9'))
      output, status = check('--version', version, '--digest', digest_of(artefact),
                             '--bytes', artefact.size.to_s, '--gem-file', artefact.to_s)

      expect(status).not_to be_success
      expect(output).to include('refused: it installs outside a checkout, stating the version it publishes')
      expect(output).to include("it states \"9.9.9\", not #{version}")
    end
  end

  it 'refuses a file that installs and answers a count the host does not' do
    Dir.mktmpdir('system-published') do |temporary|
      artefact = build_fixture(Pathname.new(temporary), :version => version, :source => another_count(version))
      output, status = check('--version', version, '--digest', digest_of(artefact),
                             '--bytes', artefact.size.to_s, '--gem-file', artefact.to_s)

      expect(status).not_to be_success
      expect(output).to include('refused: it answers the CPU count the host reports')
    end
  end

  # The name was a figure this check made one comparison of and had no example for, so a served file answering another
  # system passed it: the count beside it was right here, which leaves the name as the only figure that can be refused.
  it 'refuses a file that installs and answers a system the host does not' do
    Dir.mktmpdir('system-published') do |temporary|
      artefact = build_fixture(Pathname.new(temporary), :version => version, :source => another_name(version))
      output, status = check('--version', version, '--digest', digest_of(artefact),
                             '--bytes', artefact.size.to_s, '--gem-file', artefact.to_s)

      expect(status).not_to be_success
      expect(output).to include('refused: it answers the system the host reports')
      expect(output).to include("nowhere where the platform is #{System::OS.name}")
    end
  end

  # The job that checks a release fetches the file rather than being handed one, and no example could reach that route
  # while every example passed `--gem-file`: a file this check fetched from another name, or from a directory a previous
  # run left behind, would have been found by hand once the release was public. `--from DIR` is where the file a fetch
  # would have written already stands, so the route the workflow runs is stated without a network: the check finds the
  # file in the directory rather than building its name, because the gem's name is RubyGems' to state.
  it 'reads the file a fetch would have written, found in the directory it is given' do
    Dir.mktmpdir('system-published') do |temporary|
      served = Pathname.new(temporary).join('served')
      FileUtils.mkdir_p(served)
      artefact = build_tree(served)
      output, status = check('--version', version, '--digest', digest_of(artefact),
                             '--bytes', artefact.size.to_s, '--from', served.to_s)

      expect(status).to be_success, output
      expect(output).to include('ok: it installs outside a checkout, stating the version it publishes')
      expect(output).to include('ok: it answers the CPU count the host reports')
      expect(output).to include("published: system #{version}")
    end
  end

  # A directory holding no gem is the refusal of the fetch that would have written one, and it says so: the faults this
  # replaces were a size read from a path nothing wrote and an `Errno::ENOENT` from the digest, both of which send a
  # reader to the release's figures for a file that was never there.
  it 'refuses when the fetch finds no gem, naming the fetch rather than a check reading it' do
    Dir.mktmpdir('system-published') do |temporary|
      empty = Pathname.new(temporary).join('empty')
      FileUtils.mkdir_p(empty)
      output, status = check('--version', version, '--digest', '2' * 64, '--bytes', '28672', '--from', empty.to_s)

      expect(status).not_to be_success
      expect(output).to include("gem fetch system --version #{version} found 0 gems")
      expect(output).not_to include('refused: the file is the size')
      expect(output).not_to include('Errno')
    end
  end

  # The two routes differ in where the bytes come from and in nothing else: a check that answered one file one way when
  # it was handed it and another when a fetch wrote it would be comparing the release against the wrong copy.
  it 'answers the same file the same way, fetched or handed' do
    Dir.mktmpdir('system-published') do |temporary|
      served = Pathname.new(temporary).join('served')
      FileUtils.mkdir_p(served)
      artefact = build_tree(served)
      figures = ['--version', version, '--digest', digest_of(artefact), '--bytes', artefact.size.to_s]
      handed, = check(*figures, '--gem-file', artefact.to_s)
      fetched, = check(*figures, '--from', served.to_s)

      expect(fetched).to eq(handed)
      expect(fetched).to include("published: system #{version}")
    end
  end

  # `--bytes` and `--gem-file` are the two options whose value is constructed as it is read, so a nil reached `Integer`
  # and `Pathname` and the reader saw a TypeError from the interpreter where the contract is one line naming the option.
  it 'refuses --bytes with no value, naming the option, rather than reading nil' do
    output, status = check('--bytes')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('--bytes takes a value')
    expect(output).not_to include('TypeError')
  end

  it 'refuses --gem-file with no value the same way' do
    output, status = check('--gem-file')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('--gem-file takes a value')
    expect(output).not_to include('TypeError')
  end

  # The token after an option is another option here, not its value: read as a value, the digest would have been taken
  # as a byte count and the check would have said nothing about the count it was asked for.
  it 'refuses an option that is followed by another option, naming the first' do
    output, status = check('--bytes', '--digest', 'abc')

    expect(status.exitstatus).to eq(2), output
    expect(output).to include('--bytes takes a value')
    expect(output).not_to include('TypeError')
  end
end
