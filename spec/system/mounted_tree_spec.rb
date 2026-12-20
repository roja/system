# frozen_string_literal: true

require 'spec_helper'

# Thirty-two examples read a commit: the build a release uses, the draft check held against the tree, the size check on
# the committed bytes, the files the gemspec ships, and the transcript in `NOTES.md`. Each of them is guarded by whether
# the host runs `git`, so on a host without one it skips, the job concludes `success`, and its check is counted as a
# suite that ran. Three cells run the whole suite on a host other than the runner's own, and at `2b70dd5` all three were
# short of exactly that: Alpine skipped 32 against Ubuntu's none, FreeBSD 32, and the container 2 more, where the image
# carries `git` and refuses the mount because the checkout belongs to the runner and the container runs as root.
#
# So a step that runs the whole suite through `docker run` or in a virtual machine gives that host a `git` command and
# hands it the tree as a safe directory. Both are needed on both shapes: the checkout or the synced copy belongs to the
# runner's user, and the git reading it is the other host's own. A cell that runs a check rather than the suite is left
# alone: `packaging_check` reads the gemspec, and `container_check` reads the platform rather than a commit, so neither
# has a skip to lose.

# The fault a step leaves when the host it runs the suite on has no `git` command, and the one it leaves when the tree
# it hands that host is one git refuses to read.
NO_GIT = 'runs the suite on a host this project does not claim and gives it no git command, so the examples ' \
         'that read a commit skip there'
NO_SAFE = 'hands the tree to a host whose git does not own it and does not state it as a safe directory, so the ' \
          'examples that read this tree\'s commit skip there'

# How each kind of image is given a command: an image adds a package with `apk add` or `apt-get install`, and the
# virtual machine installs one with `pkg install`. Git has to be named on the line that installs it, so a step that
# reads `git config` is not mistaken for a step that installs it.
INSTALLS_GIT = /(?:apk\s+add|apt-get\s+install|apt\s+install|pkg\s+install|dnf\s+install|yum\s+install)[^\n]*\bgit\b/x

RSpec.describe 'the git command every cell that runs the suite elsewhere is given' do
  def root
    Pathname.new(__dir__).join('..', '..')
  end

  # Everything a step hands its host: the `run:` of an ordinary step, and the `prepare:` script and `run:` script a
  # virtual-machine action is given in `with:`, which is how the FreeBSD cell installs an interpreter and runs.
  def script(step)
    given = step['with'].is_a?(Hash) ? step['with'].values_at('prepare', 'run') : []

    [step['run'].to_s, *given.map(&:to_s)].join("\n").strip
  end

  # The commands that script holds, split where a shell would start another one, with the quoting taken off.
  def commands(step)
    script(step).split(/&&|;|\n|\|/).map { |text| text.delete(%q('"`)) }.map(&:strip).reject(&:empty?)
  end

  # Whether one command runs the suite: `gem install rspec` names the gem rather than running it, and a host that
  # carries the interpreter by path runs it as `/usr/local/bin/rspec`.
  def runs_suite?(command)
    command.gsub(/gem install\s+\S*rspec/, '').match?(%r{(\A|\s|/)rspec(\s|\z)})
  end

  # A step that runs the whole suite and names no single spec file.
  def suite_step?(step)
    commands(step).any? { |command| runs_suite?(command) } && !script(step).match?(/rspec\s+\S*_spec\.rb/)
  end

  # Whether the step runs the suite somewhere other than the runner's own host: through `docker run`, or handed to a
  # virtual-machine action.
  def elsewhere?(step)
    script(step).match?(/docker\s+run/) || step['uses'].to_s.start_with?('vmactions/')
  end

  # Whether the step gives its host a `git` command.
  def installs_git?(step)
    script(step).match?(INSTALLS_GIT)
  end

  # Whether the step hands this tree to git as a directory it may read, which the checkout's owner decides rather than
  # this repository: a container runs as root over a checkout the runner owns, and the virtual machine is handed a
  # synced copy of it.
  def hands_tree_over?(step)
    script(step).include?('safe.directory')
  end

  # What one step is short of, so that a step short of both is named once for each and a reader fixes them together.
  def step_faults(step)
    faults = []
    faults << NO_GIT unless installs_git?(step)
    faults << NO_SAFE unless hands_tree_over?(step)

    faults
  end

  # Every step of every job in the directory, as the file it is in, its name and its steps: read from every workflow
  # rather than from the ones that are short, so a job added later is held without this file being edited.
  def jobs(carried)
    carried.flat_map do |file, document|
      (document['jobs'] || {}).map { |job, body| [file, job, (body || {})['steps'] || []] }
    end
  end

  # The faults one workflow leaves, each prefixed by the file and job whose step it is, so a fault points at the job to
  # open rather than at the directory to search.
  def faults(carried)
    jobs(carried).flat_map do |file, job, steps|
      steps.grep(Hash).select { |step| suite_step?(step) && elsewhere?(step) }
           .flat_map { |step| step_faults(step).map { |fault| "#{file}:#{job} #{fault}" } }
    end
  end

  # The repository's own workflow directory, through the reader every rule over it shares.
  it 'gives every cell that runs the suite elsewhere a git command, and the tree to that git' do
    expect(faults(Workflows.carried(root))).to be_empty
  end

  # The faults that happened, one workflow per shape: a container handed the tree with no git; a container with git and
  # no safe directory; a virtual machine whose `prepare:` installs an interpreter and no git. The near misses beside
  # them are the cell that does both, the machine that installs git and states the directory, and the two steps that
  # mount the tree and run a check rather than the suite.
  it 'names the cell that states no git and the one that hands the tree over unsafely, and only those' do
    planted = {
      'quiet.yml' => { 'jobs' => { 'image' => { 'steps' => [
        { 'run' => 'docker run --rm -e SPEC_TIERS=fast,slow -v "$PWD:/app" -w /app ruby:3.4-alpine ' \
                   "sh -c 'gem install rspec --no-document && rspec spec'" }
      ] } } },
      'unsafed.yml' => { 'jobs' => { 'image' => { 'steps' => [
        { 'run' => 'docker run --rm -e SPEC_TIERS=fast,slow -v "$PWD:/app" -w /app ruby:3.4 ' \
                   "sh -c 'apt-get install -y git && gem install rspec --no-document && rspec spec'" }
      ] } } },
      'vm.yml' => { 'jobs' => { 'bsd' => { 'steps' => [
        { 'uses' => 'vmactions/freebsd-vm@v1',
          'with' => { 'prepare' => 'pkg install -y ruby rubygem-rspec',
                      'run' => "SPEC_TIERS=fast,slow\nexport SPEC_TIERS\n$ruby /usr/local/bin/rspec spec" } }
      ] } } },
      'told.yml' => { 'jobs' => { 'image' => { 'steps' => [
        { 'run' => 'docker run --rm -e SPEC_TIERS=fast,slow -v "$PWD:/app" -w /app ruby:3.4-alpine ' \
                   "sh -c 'apk add --no-cache git && git config --global --add safe.directory /app && " \
                   "gem install rspec --no-document && rspec spec'" }
      ] } } },
      'bsdtold.yml' => { 'jobs' => { 'bsd' => { 'steps' => [
        { 'uses' => 'vmactions/freebsd-vm@v1',
          'with' => { 'prepare' => 'pkg install -y ruby rubygem-rspec git',
                      'run' => "SPEC_TIERS=fast,slow\nexport SPEC_TIERS\n" \
                               "git config --global --add safe.directory '*'\n$ruby /usr/local/bin/rspec spec" } }
      ] } } },
      'checks.yml' => { 'jobs' => { 'image' => { 'steps' => [
        { 'run' => 'docker run --rm -v "$PWD:/app" -w /app ruby:3.4 ruby -Ilib script/container_check.rb' },
        { 'run' => 'docker run --rm ruby:3.4 rspec spec/system/mruby_answers_spec.rb' }
      ] } } }
    }

    expect(faults(planted)).to eq(["quiet.yml:image #{NO_GIT}", "quiet.yml:image #{NO_SAFE}",
                                   "unsafed.yml:image #{NO_SAFE}", "vm.yml:bsd #{NO_GIT}",
                                   "vm.yml:bsd #{NO_SAFE}"])
  end
end
