# frozen_string_literal: true

require 'spec_helper'

# A CHANGELOG is the only place a caller can read what changed under them, and its statements about the release it
# replaces are the ones nobody can check by running the code they have. So every statement it makes about 0.1.3 is
# read here against the published gem itself: `spec/fixtures/surface/system-0.1.3.json` holds what that gem answered,
# recorded once from `gem install system -v 0.1.3` and stamped with the version it came from, and the sections below
# are read against it rather than trusted.
#
# Two directions are checked, because a CHANGELOG goes wrong in both: it states a call or an answer the published gem
# did not have, and it states fewer changed answers than the tree actually changed.

# The section an answer changing is written in, which is the machine-readable part of the 1.0.0 entry:
#   - **`System::OS.name` on `dragonfly`**: `:unknown` in 0.1.3, `:bsd` now, ...
ANSWERS_SECTION = 'Answers that changed'

# One bullet of that section: the call, the host it was asked of, and what the bullet says.
BULLET = /^- \*\*`([\w:.?!]+)` on `([\w-]+)`\*\*: (.*?)(?=^- |\z)/m

# A call the CHANGELOG names in prose, as `System::OS.name`, or as a bare `unix?` inside a sentence about `System::OS`.
QUALIFIED = /\A(System(?:::[A-Z]\w*)*)\.([a-z_]\w*[?!]?)\z/
BARE = /\A([a-z_]\w*[?!]?)\z/
MODULE = /\A(System(?:::[A-Z]\w*)*)\z/

RSpec.describe 'the CHANGELOG' do
  def root
    Pathname.new(__dir__).join('..', '..').expand_path
  end

  # The CHANGELOG is UTF-8 by definition, whatever locale the suite runs under.
  def changelog
    File.read(root.join('CHANGELOG.md'), :encoding => Encoding::UTF_8)
  end

  # The surface of the published 0.1.3 gem, and the answers it gave each host.
  def published
    @published ||= JSON.parse(File.read(root.join('spec', 'fixtures', 'surface', 'system-0.1.3.json'),
                                        :encoding => Encoding::UTF_8))
  end

  # One release's entry, from its heading to the next heading of the same rank.
  def entry(version)
    changelog[/^## \[#{Regexp.escape(version)}\].*?(?=^## \[|\z)/m].to_s
  end

  # One `###` section of that entry, without its heading.
  def section(version, name)
    entry(version)[/^### #{Regexp.escape(name)}$(.*?)(?=^### |\z)/m, 1].to_s
  end

  # Every call a passage names, as the module it belongs to and the method. A bare name belongs to the module the
  # passage last named in full, which is how the entry lists the predicates beside `System::OS`.
  def calls_in(passage)
    context = nil
    passage.scan(/`([^`]+)`/).flatten.filter_map do |token|
      if (match = token.match(QUALIFIED))
        context = match[1]
        [context, match[2]]
      elsif (match = token.match(MODULE))
        context = match[1]
        nil
      elsif context && (match = token.match(BARE))
        [context, match[1]]
      end
    end.uniq
  end

  # What this tree answers about one host row, read in a child so the row's platform and engine are the ones the
  # library sees.
  def answers(host)
    @answers ||= {}
    @answers[host] ||= Surface.answers(host, :load_path => root.join('lib'))
  end

  # An answer as a CHANGELOG writes it: a name with a colon, or `nil`, `true` and `false` as themselves.
  def written(answer)
    case answer
    when nil then 'nil'
    when true, false then answer.to_s
    else ":#{answer}"
    end
  end

  # The answer-changing bullets, as the call, the host and the prose.
  def bullets
    section('1.0.0', ANSWERS_SECTION).scan(BULLET).map do |call, host, prose|
      { :call => call.sub('System::', ''), :host => host, :prose => prose.strip }
    end
  end

  it 'is the surface of the gem it describes, so a call it says 0.1.3 had is one that gem answered' do
    absent = calls_in(entry('0.1.3')).reject do |mod, method|
      published.fetch('modules').fetch(mod, []).include?("self.#{method}")
    end

    expect(absent).to be_empty,
                      "the 0.1.3 entry names #{absent.inspect}, which `gem install system -v 0.1.3` does not answer"
  end

  it 'keeps every call the published gem answered, so a 0.1.3 caller changes nothing' do
    kept = published.fetch('modules').flat_map do |mod, methods|
      methods.map { |method| [Object.const_get(mod), method.sub('self.', '')] }
    end

    missing = kept.reject { |owner, method| owner.respond_to?(method) }
    expect(missing.map(&:last)).to be_empty, "this tree answers no #{missing.inspect}"

    expect(missing).to be_empty
  end

  it 'warns for the 0.1.0 calls where the published gem was silent' do
    expect(published.fetch('warnings')).to be_empty

    output = IO.popen([RbConfig.ruby, '-W:deprecated', '-I', root.join('lib').to_s, '-e',
                       'require "system"; System.os; System.java?; System.jruby?'], :err => %i[child out], &:read)

    expect(output.scan('is deprecated and will be removed in 2.0').size).to eq(3)
  end

  it 'states what the published gem answered, at a host where this tree answers something else' do
    bullets.each do |bullet|
      old = published.fetch('hosts').fetch(bullet.fetch(:host)) { {} }.fetch(bullet.fetch(:call)) do
        raise "#{ANSWERS_SECTION} names #{bullet.inspect}, which the published gem was never asked"
      end
      now = answers(bullet.fetch(:host)).fetch(bullet.fetch(:call))

      expect(now).not_to eq(old), "#{bullet.fetch(:call)} on #{bullet.fetch(:host)} answered #{written(now)} in both"
      expect(bullet.fetch(:prose)).to include(written(old)).and include(written(now))
    end
  end

  # The `Added` section says what a 0.1.3 caller gains, and each bullet leads with the call it adds. A bullet whose
  # first call 0.1.3 already answered sends a reader looking for a method they had, which is how nine `System::Ruby`
  # methods were filed as new; a later name in the same bullet is context, such as `CPU.count` beside `CPU.usable`.
  it 'adds only calls the published gem lacked, or says in the bullet which ones it had' do
    already = []

    section('1.0.0', 'Added').split(/^- /).drop(1).each do |bullet|
      mod, method = calls_in(bullet).first
      next if mod.nil? || bullet.include?('0.1.3')
      next unless published.fetch('modules').fetch(mod, []).include?("self.#{method}")

      already << [bullet.lines.first.strip, [mod, method]]
    end

    expect(already).to be_empty,
                       "the Added section names calls 0.1.3 already answered, without saying so: #{already.inspect}"
  end

  # `System::VERSION` is the one constant whose class changed, so a reader coming from 0.1.3 has to be told: the
  # fixture records the class the published gem answered, and the entry has to name both.
  it 'says that VERSION changed type, and the published gem answers the type it left' do
    published_type = published.fetch('types').fetch('System::VERSION')

    expect(published_type).to eq('Version')
    expect(System::VERSION.class.name).to eq('String')

    prose = section('1.0.0', ANSWERS_SECTION)[/^- \*\*`System::VERSION`[^\n]*(?:\n(?!- )[^\n]*)*/]

    expect(prose).not_to be_nil, "#{ANSWERS_SECTION} says nothing about System::VERSION"
    expect(prose).to include("`#{published_type}`").and include('`String`')
  end

  it 'carries a statement for every answer this tree changed, so a caller reads all of them' do
    stated = bullets.map { |bullet| [bullet.fetch(:call), bullet.fetch(:host)] }

    changed = published.fetch('hosts').flat_map do |host, recorded|
      recorded.filter_map do |call, old|
        [call, host] unless answers(host).fetch(call) == old
      end
    end

    expect(stated).to match_array(changed)
  end
end
