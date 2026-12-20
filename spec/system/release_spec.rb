# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'tmpdir'
require 'fileutils'

# A release is a promise that one number describes one tree, and a caller reads that promise in the CHANGELOG. The
# check below is what a release runs, so these examples feed it the faults it exists to catch rather than trusting it
# because it passes: a CHANGELOG that has fallen behind the version, a tag citing a version nobody could install, and a
# version already published.
RSpec.describe 'the release check', :slow do
  # The tree under test, whose own copy of the check is the one every example runs.
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check reads the tree it is given, so an example can hand it a broken one without touching this checkout.
  def check(*arguments, root: repository)
    Open3.capture2e(RbConfig.ruby, repository.join('script', 'release_check.rb').to_s,
                    '--root', root.to_s, *arguments)
  end

  def version
    File.read(repository.join('lib', 'system', 'version.rb'))[/VERSION = '([^']+)'/, 1]
  end

  # What RubyGems answers under this gem's name, written where the check can read it as though it had asked, which is
  # how a fault is shown to the query without a network.
  def answer(dir, body)
    path = Pathname.new(dir).join('answer.json')
    path.binwrite(body)
    path
  end

  # A tree the check can be pointed at: a version file, a CHANGELOG and one library file to tag.
  def tree(version:, changelog:, source: "# frozen_string_literal: true\n")
    Dir.mktmpdir('system-release') do |temporary|
      FileUtils.mkdir_p(File.join(temporary, 'lib', 'system'))
      File.write(File.join(temporary, 'lib', 'system', 'version.rb'),
                 "class System\n  VERSION = '#{version}'\nend\n")
      File.write(File.join(temporary, 'lib', 'system', 'part.rb'), source)
      File.write(File.join(temporary, 'CHANGELOG.md'), changelog)
      yield temporary
    end
  end

  it 'accepts this tree, and says which version it is releasing' do
    output, status = check('--offline', '--published', '0.1.3')

    expect(status).to be_success, output
    expect(output).to include(version)
  end

  it 'says a check was skipped rather than passing one it never ran' do
    output, status = check('--offline')

    expect(status).to be_success, output
    expect(output).to include('skipped: the version is above every published one')
    expect(output).not_to include('ok: the version is above every published one')
  end

  it 'refuses a CHANGELOG whose newest entry is not the version the gemspec ships' do
    changelog = "## [0.9.0] - 2026-01-01\n\n- something.\n"

    tree(:version => '1.0.0', :changelog => changelog) do |temporary|
      output, status = check('--offline', :root => temporary)

      expect(status).not_to be_success, output
      expect(output).to include('0.9.0').and include('1.0.0')
    end
  end

  it 'refuses a tag naming a version the CHANGELOG never shipped' do
    changelog = "## [1.0.0] - 2026-12-06\n\n- something.\n"
    source = "#   # @since 0.2.0\n"

    tree(:version => '1.0.0', :changelog => changelog, :source => source) do |temporary|
      output, status = check('--offline', :root => temporary)

      expect(status).not_to be_success, output
      expect(output).to include('0.2.0')
    end
  end

  it 'refuses a version RubyGems already carries' do
    output, status = check('--offline', '--published', version)

    expect(status).not_to be_success, output
    expect(output).to include('already published')
  end

  it 'ships a CHANGELOG whose newest entry is the version in version.rb' do
    changelog = repository.join('CHANGELOG.md')

    expect(changelog).to exist
    expect(File.read(changelog, :encoding => Encoding::UTF_8)[/^## \[([^\]]+)\] - /, 1]).to eq(version)
  end

  # `--published` takes a value, and an option given none used to reach the split as nil, so a reader got a backtrace
  # where the contract is one line naming the option.
  it 'refuses --published with no value, naming the option, rather than reading nil' do
    tree(:version => '1.0.0', :changelog => "## [1.0.0] - 2026-12-06\n\n- something.\n") do |temporary|
      output, status = check('--published', :root => temporary)

      expect(status.exitstatus).to eq(2), output
      expect(output).to include('--published')
      expect(output).not_to include('NoMethodError')
    end
  end

  # The fault of 10 Dec: a gem name RubyGems has never carried answers 404 with `This rubygem could not be found.` and a
  # zero from curl, so the body reached the parser and the gate died with a backtrace after printing four checks as
  # passed. A reader of those four lines cannot tell them from the output of a gate that held.
  it 'refuses an answer that is not the list of versions, naming what came back rather than dying in the parser' do
    Dir.mktmpdir('system-release') do |temporary|
      path = answer(temporary, "This rubygem could not be found.\n")
      output, status = check('--published-answer', path.to_s)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include('refused: the published versions').and include('This rubygem could not be found.')
      expect(output).not_to include('JSON::ParserError')
    end
  end

  it 'refuses an empty answer as no answer, so a gate that read nothing does not read as one that held' do
    Dir.mktmpdir('system-release') do |temporary|
      output, status = check('--published-answer', answer(temporary, '').to_s)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include('no answer')
    end
  end

  # The API answers some faults with an object, `{"error": "..."}`, which is not a list of versions: read as one it
  # raises a TypeError from `fetch` rather than the one line this check's contract is.
  it 'refuses an answer that is an object rather than a list, naming what came back' do
    Dir.mktmpdir('system-release') do |temporary|
      path = answer(temporary, %({"error": "Something went wrong"}\n))
      output, status = check('--published-answer', path.to_s)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include('Something went wrong')
      expect(output).not_to include('TypeError')
    end
  end

  # A list whose entry names no version reaches `Gem::Version.new(nil)` and dies there, two checks later, so the entry
  # is refused where it is read.
  it 'refuses an entry that names no version, rather than comparing this version with nothing' do
    Dir.mktmpdir('system-release') do |temporary|
      path = answer(temporary, %([{"number": "0.1.3"}, {"name": "system"}]\n))
      output, status = check('--published-answer', path.to_s)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include('names no version')
      expect(output).not_to include('TypeError')
    end
  end

  # A refusal that refused every answer would pass the examples above and be useless, so the route that reads an
  # answer is shown placing this tree's version above one.
  it 'places the version above a list the answer states, so the refusal is about the answer' do
    Dir.mktmpdir('system-release') do |temporary|
      path = answer(temporary, %([{"number": "0.1.3"}, {"number": "0.1.2"}]\n))
      output, status = check('--published-answer', path.to_s)

      expect(status).to be_success, output
      expect(output).to include('ok: the version is above every published one')
    end
  end

  it 'refuses an answer file it cannot read, naming the file rather than a backtrace from the open' do
    Dir.mktmpdir('system-release') do |temporary|
      output, status = check('--published-answer', Pathname.new(temporary).join('nosuch.json').to_s)

      expect(status.exitstatus).to eq(2), output
      expect(output).to include('could not be read').and include('nosuch.json')
    end
  end
end
