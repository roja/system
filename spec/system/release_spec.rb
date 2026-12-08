# frozen_string_literal: true

require 'spec_helper'
require 'open3'
require 'tmpdir'
require 'fileutils'

# A release is a promise that one number describes one tree, and a caller reads that promise in the CHANGELOG. The
# check below is what a release runs, so these examples feed it the faults it exists to catch rather than trusting it
# because it passes: a CHANGELOG that has fallen behind the version, a tag citing a version nobody could install, and a
# version already published.
RSpec.describe 'the release check' do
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
end
