# frozen_string_literal: true

require 'spec_helper'

# Callers read these answers off the namespace, so a method that appears or disappears unannounced breaks them
# silently, and a method whose arrival depends on the interpreter's own constants makes the surface move under a
# caller's feet without a release note. The list below is the contract: changing it is a deliberate edit here.
# The names a caller may write that the two hashes below cannot hold. A hash is keyed by the object it reaches, and
# `System::Env` is the same module as `System::Environment`, so writing both rows would keep one and drop the other in
# silence. A caller writes the short name all the same, so it is listed here and asked for in a process of its own.
ALIASES = %w[System::Env].freeze

RSpec.describe 'the public API' do
  # Where the child interpreter below finds the tree under test.
  def lib
    Pathname.new(__dir__).join('..', '..', 'lib').expand_path.to_s
  end

  def api
    {
      System => %i[java? jruby? operating_system os],
      System::OS => %i[aix? bsd? current cygwin? darwin? detect dragonfly? flavour freebsd? hpux? irix? linux? list
                       name netbsd? openbsd? osx? solaris? unix? unknown? windows?],
      System::OS::Types => %i[== === flavour list os_name to_sym],
      System::CPU => %i[adapter adapter= count usable],
      System::Memory => %i[adapter adapter= available_bytes total_bytes],
      System::Uptime => %i[adapter adapter= seconds],
      System::LoadAverage => %i[adapter adapter= fifteen_minutes five_minutes one_minute],
      System::Filesystem => %i[adapter adapter= mounts],
      System::Ruby => %i[copyright copyright? description description? engine engine? engine_version engine_version?
                         java? jruby? language name patchlevel patchlevel? platform platform? release_date
                         release_date? revision revision? ruby? version version?],
      System::Environment => %i[executable_exists? exist? path path?],
      System::Env => %i[executable_exists? exist? path path?]
    }
  end

  # The objects a caller holds rather than calls: their instance methods are the contract.
  def instance_api
    {
      System::Dimensions => %i[height height= to_a to_h to_s width width=],
      System::Filesystem::Mount => %i[device path size_bytes]
    }
  end

  it 'answers exactly the listed methods on each namespace' do
    answered = api.to_h { |namespace, _| [namespace, namespace.methods(false).sort] }
    announced = api.transform_values(&:sort)

    expect(answered).to eq(announced)
  end

  it 'answers exactly the listed methods on each object a caller is given' do
    answered = instance_api.to_h { |object, _| [object, object.instance_methods(false).sort] }
    announced = instance_api.transform_values(&:sort)

    expect(answered).to eq(announced)
  end

  # A name and the methods behind it are one promise, and a caller meets it in a process that has done nothing but
  # require the library. One name per process, because a name that resolves only after a neighbour has been read is
  # exactly the fault this holds: `System::Env` is an alias defined beside `Environment`, in a file the entry point
  # registered for `Environment` alone, so a program that asked for the short name first raised NameError while one that
  # asked for the long name first never saw it.
  it 'resolves every name it announces in a process that has only required the library' do
    names = (api.keys + instance_api.keys).map(&:to_s) + ALIASES

    unresolved = names.reject do |name|
      _output, status = InlineScript.run("require 'system'\nObject.const_get(#{name.inspect})\n", '-I', lib)
      status.success?
    end

    expect(unresolved).to be_empty, "a name the library announces does not resolve: #{unresolved.join(', ')}"
  end

  # The 0.1 calls go in 2.0 and warn until then, once each. `HostSystem` is a constant, and a constant cannot warn
  # without closing over constant lookup, so only the calls warn. A fresh interpreter is what makes the count exact:
  # the warning is process-global, so counting it inside this suite would depend on which example ran first.
  describe 'the 0.1 compatibility layer' do
    it 'warns once for each deprecated call and still answers the 0.1.3 result' do
      script = <<~RUBY
        require 'system'
        Warning[:deprecated] = true
        3.times do
          System.os
          System.operating_system
          System.java?
          System.jruby?
        end
        puts [System.os, System.operating_system, System.java?, System.jruby?, HostSystem == System].inspect
      RUBY

      output, status = InlineScript.run(script, '-I', lib)
      raise "the run failed: #{output}" unless status.success?

      warnings, answers = output.lines.map(&:chomp).partition { |line| line.include?('deprecated') }
      os_name = System::OS.name.inspect
      calls = %w[System.os System.operating_system System.java? System.jruby?]

      expect(warnings.map { |line| line[/System\.\w+\??/] }).to eq(calls)
      expect(warnings).to all(include('2.0'))
      expect(answers).to eq(["[#{os_name}, #{os_name}, #{System::Ruby.java?}, #{System::Ruby.jruby?}, true]"])
    end
  end
end
