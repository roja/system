# frozen_string_literal: true

# The gem mruby builds. mruby has no RubyGems, no `require` and no `autoload`, so this file answers what a gemspec
# answers for Ruby: which files the library is, in the order they have to be read, and what the build states about the
# interpreter it produces.
#
#   conf.gem :gemdir => '/path/to/system' do |gem|
#     gem.cc.defines << 'MRB_SYSTEM_PLATFORM=\\"x86_64-linux-gnu\\"'
#   end
#
# A build that sets no define produces a library whose `System::Ruby.platform` answers nil, which is the answer the
# library gives on any interpreter that states none.
MRuby::Gem::Specification.new('mruby-system') do |spec|
  spec.license = 'MIT'
  spec.authors = ['Roja Buck', 'Ryan Scott Lewis']
  spec.summary = 'what the host reports, in an interpreter that has no loader'

  lib = File.join(__dir__, 'lib')

  # One glob rather than a second list of files: a file added under lib/ reaches this build, so the set the gem carries
  # and the set the gemspec packages cannot drift apart.
  files = Dir.glob(File.join(lib, '**', '*.rb'))

  # Nothing here can defer a file the way `autoload` does on a full interpreter, so a file is read after the files it
  # names. The edges are the library's own `require` lines, read from it rather than written down a second time, and a
  # name that is not one of its files is a facility mruby answers through the shim.
  named = files.to_h { |file| [file.delete_prefix("#{lib}/").delete_suffix('.rb'), file] }
  needs = files.to_h do |file|
    [file, File.read(file).scan(/^\s*require\s+'([^']+)'/).flatten.filter_map { |name| named[name] }]
  end
  ordered = []
  read = lambda do |file, path|
    next if ordered.include?(file)
    raise "mrbgem: #{file} requires itself" if path.include?(file)

    needs[file].each { |needed| read.call(needed, path + [file]) }
    ordered << file
  end
  files.sort.each { |file| read.call(file, []) }

  # The shim is read first because every file after it calls the two loader methods it answers.
  spec.rbfiles = [File.join(__dir__, 'mrblib', 'loader.rb')] + ordered
end
