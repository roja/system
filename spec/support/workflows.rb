# frozen_string_literal: true

require 'pathname'
require 'yaml'

# Every workflow a repository carries, parsed.
#
# Four rules are written over the directory rather than over a list of names, so a workflow added later is held by each
# of them without the file that holds the rule being edited: the deadline every job states, the concurrency group a run
# joins, the crash report a JVM job leaves, and the matrix a claim is read from. They all read the directory through
# here, so the extension, the encoding and the alias setting are decided once rather than in each copy.
#
# Both extensions are read because GitHub runs a workflow named `.yaml` as well as one named `.yml`: a glob over one of
# them holds four files while the directory carries five, and every rule written over it exempts the file it did not
# see, which is success rather than a failure. `spec/system/workflows_spec.rb` holds that.
module Workflows
  # The files GitHub would run, by the name a reader would open, in the order the directory lists them. Each document is
  # parsed with aliases read, since a workflow states them and `safe_load` refuses them by default.
  def self.carried(root)
    Pathname.new(root).join('.github', 'workflows').glob('*.{yml,yaml}').sort.to_h do |path|
      [path.basename.to_s, YAML.safe_load(File.read(path, :encoding => Encoding::UTF_8), :aliases => true)]
    end
  end
end
