# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'
require 'yaml'

# A workflow that states no `permissions:` block is given the repository's default token, and this repository's default
# is `write`: every job of it can push to the branch it read from. Two of the five workflows stated no block, which
# between them is thirteen jobs and twenty-two cells, and none of them writes: they check out, install an interpreter,
# run the suite, and upload a crash report when one is left. The scope they held was one nobody had asked for, which is
# the shape of every incident a token in a read-only job causes.
#
# Three workflows here already state theirs, so the rule is the repository's own rather than one this check invents:
# `hidden.yml` asks the API for a finished run and states `actions: read`, and `draft.yml` states `contents: write`
# because a draft is not returned to a token without it, which its own comment records. A block that grants everything
# is the default written down, so `write-all` is refused as well: the point of stating a scope is to be narrower than
# what the runner would have handed over anyway.
#
# The rule is read from every workflow in the directory rather than from the two that broke it, so a workflow added
# later is held without this file being edited again.

# The fault a workflow with no block leaves, named once because the example that plants it quotes it back.
NO_SCOPE = 'states no permissions block, so every job holds the repository default token, which can write'

# The fault a block that grants everything leaves: the default, written down where a reader would take it for a
# decision.
WRITE_ALL = 'grants every scope rather than naming the ones its jobs need'

RSpec.describe 'the token scope every workflow states' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # Every workflow a directory carries, by file name, parsed: the rule is asked of each rather than of the two that
  # answered nothing when it was written. Both extensions are read, since GitHub runs a workflow named either way and a
  # glob over one of them would hold four files while the directory carried five.
  def workflows(dir = root)
    dir.join('.github', 'workflows').glob('*.{yml,yaml}').sort.to_h do |path|
      [path.basename.to_s, YAML.safe_load(File.read(path, :encoding => Encoding::UTF_8), :aliases => true)]
    end
  end

  # The faults one workflow's own document leaves, in the order they would be read.
  def scope_faults(parsed)
    stated = parsed['permissions']
    return [NO_SCOPE] if stated.nil?
    return [WRITE_ALL] if stated == 'write-all'
    return [WRITE_ALL] if stated.is_a?(Hash) && stated.key?('write-all')

    []
  end

  # The faults every workflow leaves, each line prefixed by the file it belongs to: a fault that named no file would
  # leave a reader to open all five. Handed the workflows it reads, so an example can plant the fault this check is
  # meant to catch and the real files are read through the same method.
  def workflow_faults(carried)
    carried.flat_map { |name, parsed| scope_faults(parsed).map { |fault| "#{name} #{fault}" } }
  end

  # Every workflow in the repository states a scope, and none of them grants the default by another name.
  it 'states a token scope in every workflow, and none broader than the jobs behind it' do
    expect(workflow_faults(workflows)).to be_empty
  end

  # The fault that happened here, in the form the real directory shows it: a workflow answering every push, every pull
  # request and the weekly run, holding a token that can write, around jobs that only read. It sits beside one that
  # states its scope, and only the blockless file is named, so a fault points at the file to open rather than at the
  # directory to search.
  it 'names the workflow that states no block, and only that one' do
    planted = { 'reads.yml' => { 'permissions' => { 'contents' => 'read' } },
                'inherits.yml' => { 'on' => { 'push' => nil } } }

    expect(workflow_faults(planted)).to eq(["inherits.yml #{NO_SCOPE}"])
  end

  # A block that says `write-all` states the default rather than a decision, which is the fault above in a form that
  # reads like an answer.
  it 'names a workflow whose block grants every scope' do
    expect(scope_faults({ 'permissions' => { 'write-all' => nil } })).to eq([WRITE_ALL])
    expect(scope_faults({ 'permissions' => 'write-all' })).to eq([WRITE_ALL])
  end

  # A workflow may be named `.yaml` as well as `.yml`, and GitHub runs either, so a glob over one extension would hold
  # four workflows while the directory carried five. Planted in a directory of its own, since the files a caller ships
  # are not the subject here and a sixth workflow is not something this file should need editing for.
  it 'reads a workflow named .yaml as well as one named .yml' do
    Dir.mktmpdir('system-scopes') do |temporary|
      carried = Pathname.new(temporary).join('.github', 'workflows')
      FileUtils.mkdir_p(carried)
      File.write(carried.join('clock.yaml'), { 'on' => { 'schedule' => [] } }.to_yaml)
      File.write(carried.join('reads.yml'), { 'permissions' => { 'contents' => 'read' } }.to_yaml)

      expect(workflow_faults(workflows(Pathname.new(temporary)))).to eq(["clock.yaml #{NO_SCOPE}"])
    end
  end
end
