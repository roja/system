# frozen_string_literal: true

require 'json'
require 'open3'
require 'pathname'

# The hosts a CHANGELOG's account of 0.1.3 is checked against, each presented by the three strings an interpreter
# reports about itself: the platform, the build configuration's host system and vendor, and the engine. `surface_child`
# reads one row in a fresh interpreter, so the row is answered by whichever library that child loads: the published
# 0.1.3 gem when a fixture was recorded, and this tree when the suite runs.
#
# A row's name is the name a CHANGELOG uses for that host, so a statement about a host can be looked up rather than
# restated.
module Surface
  ROWS = {
    'linux' => { :platform => 'x86_64-linux-gnu', :host_os => 'linux-gnu', :engine => 'ruby' },
    'osx' => { :platform => 'arm64-darwin22', :host_os => 'darwin22', :engine => 'ruby',
               :build_vendor => 'apple' },
    'freebsd' => { :platform => 'amd64-freebsd13', :host_os => 'freebsd13', :engine => 'ruby' },
    'dragonfly' => { :platform => 'x86_64-dragonfly4.0', :host_os => 'dragonfly4.0-release', :engine => 'ruby' },
    'sunos' => { :platform => 'sparc-solaris2.11', :host_os => 'sunos5.11', :engine => 'ruby' },
    'aix' => { :platform => 'powerpc-aix7.1', :host_os => 'aix7.1', :engine => 'ruby' },
    'irix' => { :platform => 'mips-irix6.5', :host_os => 'irix6.5', :engine => 'ruby' },
    'hpux' => { :platform => 'ia64-hpux11.31', :host_os => 'hp-ux11.31', :engine => 'ruby' },
    'mingw' => { :platform => 'x64-mingw-ucrt', :host_os => 'mingw32', :engine => 'ruby' },
    'mswin' => { :platform => 'i386-mswin32', :host_os => 'mswin32', :engine => 'ruby' },
    'truffleruby' => { :platform => 'x86_64-linux', :host_os => 'linux-gnu', :engine => 'truffleruby' }
  }.freeze

  ROOT = Pathname.new(__dir__).join('..', '..').expand_path

  CHILD = Pathname.new(__dir__).join('..', 'child', 'surface_child.rb').expand_path

  class << self
    # What the library on `load_path` answers about one row.
    #
    # @param name [String] the row's name.
    # @param load_path [Pathname, String] the library the child loads.
    # @param environment [Hash] anything else the child needs, such as the gem directory a published gem is installed
    #   in.
    # @return [Hash] the answers, keyed as the child writes them.
    def answers(name, load_path:, environment: {})
      @answers ||= {}
      @answers[[name.to_s, load_path.to_s]] ||= ask(name, load_path, environment)
    end

    private

    # A row's answers are a pure function of the row and the library that reads it, so each is read in one child and
    # kept: a suite that asks about eleven hosts does not start eleven interpreters per example. The row travels on the
    # child's standard input, since the double quotes JSON writes it with are what a command line can lose on the way to
    # an interpreter.
    def ask(name, load_path, environment)
      output, status = Open3.capture2e(clean(environment), RbConfig.ruby, '-I', load_path.to_s, CHILD.to_s,
                                       :stdin_data => JSON.generate(ROWS.fetch(name).transform_keys(&:to_s)))

      raise "surface_child could not answer #{name}: #{output}" unless status.success?

      JSON.parse(output)
    end

    # A child inherits none of this process's bundler setup: the library under test is chosen by `load_path`, and a
    # published gem would otherwise be read through this tree's Gemfile.
    def clean(environment)
      { 'RUBYOPT' => nil, 'RUBYLIB' => nil, 'BUNDLE_GEMFILE' => nil, 'BUNDLE_BIN_PATH' => nil }.merge(environment)
    end
  end
end
