# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'
require 'yaml'

# Four rules here are written over the workflow directory rather than over a list of names, so a workflow added later is
# held by each of them without the file that holds the rule being edited: the deadline every job states, the concurrency
# group a run joins, the crash report a JVM job leaves, and the matrix a claim is read from. GitHub runs a workflow
# named `.yaml` as well as one named `.yml`, so a reader whose glob names one extension answers four files for a
# directory that carries five, and each rule written over it exempts the workflow it did not see while concluding
# success.
#
# That is the fault a review of the first commit of the token scope found in one of the five readers, and the reason the
# extension is read once, here, rather than in each rule.
RSpec.describe 'the workflows every rule reads' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # The fault this holds, in the form a directory shows it: a workflow named `.yaml` stated beside one named `.yml`, and
  # only the second read. It is planted in a directory of its own, since the files this repository carries are not what
  # decides it and a sixth workflow is not something this file should need editing for.
  it 'carries a workflow named .yaml beside one named .yml' do
    Dir.mktmpdir('system-workflows') do |temporary|
      carried = Pathname.new(temporary).join('.github', 'workflows')
      FileUtils.mkdir_p(carried)
      File.write(carried.join('clock.yaml'), { 'on' => { 'schedule' => [] } }.to_yaml)
      File.write(carried.join('reads.yml'), { 'permissions' => { 'contents' => 'read' } }.to_yaml)

      expect(Workflows.carried(Pathname.new(temporary)).keys).to eq(%w[clock.yaml reads.yml])
    end
  end

  # The other half of it: a reader that answers a fixed list of names, or one extension, is compared here with every
  # file of the directory it claims to read, so a workflow it leaves out is named rather than counted. The extensions
  # are tested on the name rather than globbed again, so this asks the directory rather than repeating the reader.
  it 'carries every workflow the repository holds, and no other file beside them' do
    directory = root.join('.github', 'workflows')
    on_disk = Dir.children(directory).grep(/\.ya?ml\z/).sort

    expect(Workflows.carried(root).keys).to eq(on_disk)
    expect(on_disk).to include('ci.yml')
  end
end
