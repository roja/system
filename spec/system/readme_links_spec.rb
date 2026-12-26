# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'open3'
require 'pathname'
require 'rbconfig'
require 'tmpdir'

# A gem ships `lib/`, `LICENSE` and `README.md`, so the README a reader installs with it is the copy they read, and a
# reference in that copy to a file the gem does not carry is a dead end where they are standing. Four such references
# were in the copy that ships, found by reading a build rather than the checkout, and the README now points at the
# repository for them, so the reading is this check's and the tree it reads is one it passes. A check is worth what the
# faults it refuses are worth: these examples hand it a README whose one link resolves, one whose links do not, a
# header whose `srcset` list and markdown title would be lost by a plain scan for a URL, a gem carrying no README at
# all, and a tree whose gemspec cannot be named.
RSpec.describe 'the README links check', :slow do
  # The tree the check in this checkout belongs to.
  def repository
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The check in this tree, run the way a contributor runs it: at this tree, or at one an example built.
  def check(*arguments)
    Open3.capture2e(RbConfig.ruby, repository.join('script', 'readme_links.rb').to_s, *arguments)
  end

  # A tree whose gem can be read: one library file, a licence, the README the example wrote, and a gemspec shipping the
  # files the example names. The README is written as bytes, because a text write on Windows turns every newline into
  # two, and an example that counts references is counting lines.
  def fixture(into, readme:, carried: %w[lib/one.rb LICENSE README.md])
    FileUtils.mkdir_p(into.join('lib'))
    into.join('lib', 'one.rb').write("# frozen_string_literal: true\n")
    into.join('LICENSE').write("MIT\n")
    into.join('README.md').binwrite(readme)
    into.join('one.gemspec').write(<<~SPEC)
      Gem::Specification.new do |s|
        s.name = 'readme-links-fixture'
        s.version = '1.0.0'
        s.summary = 'a tree for the README links check to read'
        s.authors = ['an example']
        s.files = #{carried.inspect}
        s.license = 'MIT'
      end
    SPEC
    into
  end

  # The references this check answers with, as the path each line names.
  def named(output)
    output.lines.filter_map { |line| line[/`([^`]+)`/, 1] }
  end

  it 'passes in silence on a gem whose reference resolves, and says nothing about a link that leaves it' do
    Dir.mktmpdir('readme-links') do |temporary|
      readme = "[the licence](LICENSE), [the source](https://github.com/roja/system) and [here](#usage)\n"
      root = fixture(Pathname.new(temporary).join('tree'), :readme => readme)
      output, status = check('--root', root.to_s)

      expect(status).to be_success, output
      expect(output).to be_empty
    end
  end

  it 'names a reference the gem does not carry, and refuses the gem that carries it without' do
    Dir.mktmpdir('readme-links') do |temporary|
      root = fixture(Pathname.new(temporary).join('tree'),
                     :readme => "The measurements behind those figures are in\n[docs/evidence.md](docs/evidence.md).\n")
      output, status = check('--root', root.to_s)

      expect(status.exitstatus).to eq(1), output
      expect(named(output)).to eq(['docs/evidence.md'])
    end
  end

  # A header states its URLs twice over, in a `srcset` list where each entry carries a descriptor, and a markdown link
  # may state its title after the URL. A scan that took the attribute or the bracket as one string would miss both.
  it 'reads a srcset list, a picture source and a markdown title, and names every file the gem leaves out' do
    Dir.mktmpdir('readme-links') do |temporary|
      root = fixture(Pathname.new(temporary).join('tree'), :readme => <<~README)
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/assets/logo-dark.svg 1x, docs/assets/logo-dark@2x.svg 2x">
          <img src="docs/assets/logo.svg" alt="system">
        </picture>

        [the changelog](CHANGELOG.md "every place an answer changed")
      README
      output, status = check('--root', root.to_s)

      expect(status.exitstatus).to eq(1), output
      expect(named(output)).to contain_exactly('docs/assets/logo-dark.svg', 'docs/assets/logo-dark@2x.svg',
                                               'docs/assets/logo.svg', 'CHANGELOG.md')
    end
  end

  it 'refuses a gem carrying no README, because a check that read nothing has verified nothing' do
    Dir.mktmpdir('readme-links') do |temporary|
      root = fixture(Pathname.new(temporary).join('tree'), :readme => '', :carried => %w[lib/one.rb LICENSE])
      root.join('README.md').delete
      output, status = check('--root', root.to_s)

      expect(status.exitstatus).to eq(2), output
      expect(output).to include('no README')
    end
  end

  it 'refuses a tree whose gemspec cannot be named' do
    Dir.mktmpdir('readme-links') do |temporary|
      root = fixture(Pathname.new(temporary).join('tree'), :readme => "[the licence](LICENSE)\n")
      FileUtils.cp(root.join('one.gemspec'), root.join('two.gemspec'))
      output, status = check('--root', root.to_s)

      expect(status.exitstatus).to eq(2), output
      expect(output).to include('2 gemspecs')
    end
  end

  # The reading that found this issue, taken the way a contributor takes it, and held to the tree rather than to a
  # fixture: this tree's README points at the repository for everything the gem does not carry, so the check answers in
  # silence. The set the shortest scan finds is stated beside it, so a reference edited back to a dead end fails here
  # rather than only in the release procedure.
  it 'passes in silence on this tree, whose README points at the repository for what the gem does not carry' do
    output, status = check

    expect(status.exitstatus).to eq(0), output
    expect(output).to be_empty
    expect(carried).not_to be_empty
    expect(linked).to be_empty
  end

  # The files the gem carries, asked of the gemspec rather than of git, because that list is the one a build packs and
  # it answers on a host where git cannot: the container job mounts this tree as another user, where git refuses it and
  # the gemspec's fallback states the same files.
  def carried
    @carried ||= Gem::Specification.load(repository.join('system.gemspec').to_s).files
  end

  # The relative references this tree's README makes to a file the gem does not carry, read from the README by the
  # shortest scan that answers it rather than by this check's own reader, so the example is not the check agreeing with
  # itself. It reads the markdown links and the HTML attributes alike, and drops the URLs that name another host. The
  # encoding is named because the README holds bytes outside ASCII and the C locale hands a reader US-ASCII instead.
  def linked
    @linked ||= stated.reject(&:empty?) - carried
  end

  # Every reference the README makes, cut to the path it names: one URL out of a `srcset` entry or a markdown target,
  # with the shape that names another scheme, host or fragment already taken off.
  def stated
    body = repository.join('README.md').read(:encoding => Encoding::UTF_8)
    marks = body.scan(/\]\(([^)#\s]+)/).flatten + body.scan(/\b(?:href|src|srcset)="([^"]*)"/).flatten
    marks.flat_map { |value| value.split(',') }.map { |value| value.strip.split(/\s+/).first.to_s }
         .grep_v(%r{\A(?:[a-z][a-z0-9+.-]*:|//|#)})
  end
end
