# frozen_string_literal: true

require_relative 'lib/system/version'

Gem::Specification.new do |s|
  s.name        = 'system'
  s.version     = System::VERSION
  s.summary     = 'A pure ruby interface to the current system: OS, CPU, memory, mounts, and nothing to install.'
  s.description = 'A pure ruby interface to the current system: the operating system, CPU count, memory, uptime, ' \
                  'load average, mounted filesystems and environment, each from the sources the platform itself ' \
                  'keeps, with no runtime dependency and no native code.'

  s.authors     = ['Roja Buck', 'Ryan Scott Lewis']
  s.email       = ['roja@arbia.co.uk', 'ryan@rynet.us']
  s.homepage    = 'https://github.com/roja/system'
  s.license     = 'MIT'

  s.required_ruby_version = '>= 3.1'
  s.require_paths = ['lib']

  # Shipped files come from git, so the gem never carries a stale hand-written list. The glob is the fallback for a
  # tree without a checkout, such as one unpacked from a source archive, and for a host with no git command, where
  # reading the gemspec would otherwise fail and answer nothing at all. `File::FNM_DOTMATCH` is what makes the two
  # routes agree: git tracks a file whose name begins with a dot and a glob passes over one, so without it the same
  # tree builds a different gem on a host with a git command and on one without, silently.
  tracked = begin
    `git ls-files -- lib LICENSE README.md`.split("\n")
  rescue SystemCallError
    []
  end
  if tracked.empty?
    tracked = Dir.glob('{lib/**/*,LICENSE,README.md}', File::FNM_DOTMATCH).select { |path| File.file?(path) }
  end
  s.files = tracked
  s.metadata = {
    'source_code_uri' => s.homepage,
    'changelog_uri' => "#{s.homepage}/blob/master/CHANGELOG.md",
    'bug_tracker_uri' => "#{s.homepage}/issues",
    'rubygems_mfa_required' => 'true'
  }

  # System has no runtime dependencies and no native code, which is the whole point of it.
  # Development dependencies live in the Gemfile, so the gem itself declares nothing to install.
end
