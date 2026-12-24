# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

# The parts of reading a cgroup that do not depend on which resource is asked about: the cgroup this process is in,
# the chain of directories above it, and the files written in them. The memory controller uses these, and the CPU
# controller asks the same three questions about its own files.
RSpec.describe System::Helpers::Cgroup do
  # Version 2 states the cgroup on the line with the number 0 and no controller.
  it 'answers the version 2 path from the line with no controller' do
    expect(described_class.path("0::/user.slice/session.scope\n", :controller => nil))
      .to eq('/user.slice/session.scope')
  end

  # Version 1 states it once per hierarchy, on the line whose comma-separated controllers include the one asked for.
  it 'answers the version 1 path of the controller asked for' do
    text = "12:memory:/docker/abc\n11:cpu,cpuacct:/docker/def\n"

    expect([described_class.path(text, :controller => 'memory'), described_class.path(text, :controller => 'cpu')])
      .to eq(['/docker/abc', '/docker/def'])
  end

  # A host without a cgroup, or one whose hierarchy keeps another controller, names nothing: the empty path is the
  # root of the hierarchy, which is the only directory left to read.
  it 'answers an empty path where no line names the controller' do
    text = "12:memory:/docker/abc\n"

    expect([described_class.path(text, :controller => 'cpu'), described_class.path(nil, :controller => 'cpu')])
      .to eq(['', ''])
  end

  # A limit on a systemd unit or a container is written below the root, so every directory from this process's own up
  # to the root is read, nearest first.
  it "walks from the process's own directory to the root, nearest first" do
    expect(described_class.directories('/sys/fs/cgroup', '/a/b'))
      .to eq(['/sys/fs/cgroup/a/b', '/sys/fs/cgroup/a', '/sys/fs/cgroup'])
  end

  # A hierarchy that is not mounted, or a controller that keeps no such file, states nothing rather than raising.
  it 'reads nothing where the file is absent' do
    Dir.mktmpdir('cgroups') do |root|
      expect(described_class.read(root, 'memory.max')).to be_nil
    end
  end
end
