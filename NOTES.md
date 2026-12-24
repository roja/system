# Developer Notes

* Must be a `Class` rather than a `Module` for cross-implementation reasons: `System` already exists as a class
  within JRuby.
* Use [semantic versioning](https://semver.org/).
* Documentation in [YARD](http://rubydoc.info/docs/yard/file/docs/GettingStarted.md).

## Setup Development Environment

```sh
$ bundle install
$ bundle exec rake
```

`rake` lints with RuboCop and runs the specs. `bundle exec rspec` runs them on their own, and `SPEC_TIERS=fast,slow`
adds the slower ones.

## Releasing

### Checklist

* The account that will push still owns the gem, and that account has MFA on. `gem owner --remote system` names the
  owners, and the RubyGems profile states the second. Check both before the first command rather than after the last,
  because a push from an account that has lost ownership is the one step here that a yank cannot undo
* `ruby script/release_check.rb` passes: the CHANGELOG's newest entry is the version about to be pushed, every
  `@since` and `@deprecated` names a version in it, and the version is above the last one published on RubyGems
* `ruby script/draft_check.rb` passes: the draft release this repository carries states the gem the tree builds, in its
  body and in the file attached to it
* `ruby script/readme_links.rb` answers: it names every reference `README.md` makes to a file the gem does not carry,
  which in the copy a reader installs is a dead end where they are standing. The four it names today are known and wait
  on a decision about what the gem should ship; a fifth is a release blocker, so read what it names rather than its exit
  code
* `ruby script/build_gem.rb` writes the file that release states, into `pkg/`: it builds the commit rather than the
  working copy, and its one line names the digest the release body carries
* A new Ruby minor's cell in `.github/workflows/ci.yml` and the newest version in the README's support line move in
  the same land: the line states the range the matrix runs, and `spec/system/claims_spec.rb` holds both ends of it
* All tests pass
* RuboCop passes
* Documentation coverage is not measured here and no bar is claimed: no group of the `Gemfile` installs `yardstick`
  and no rake task applies it, and the tool's own command line reports its default rules rather than any set this
  project chooses. The YARD comments are reviewed by hand when the documentation is the question.
* Changes committed and pushed

### Deploying

Two comparisons stand around the push: one before it, one after it. Each answers in silence when it has nothing to
report, so a command that prints nothing has passed, and a line of output has not.

```sh
$ ruby script/release_check.rb
$ ruby script/draft_check.rb --tag v2.1.0
```

The second builds the gem from the committed tree, so uncommitted work is never what gets compared. Silence and a zero
exit mean the draft release's body and the file attached to it are that gem, byte for byte. A line of output and a
non-zero exit name the two values that disagree, and the push waits until they agree.

The gem those two comparisons speak of is the one build this project has, and it answers with the file it wrote:

```sh
$ ruby script/build_gem.rb
built: pkg/system-2.1.0.gem 45568 bytes sha256 2d15b2cb… RubyGems 3.6.9
```

The bytes above are what any build of the commit being released answers, and `spec/system/notes_spec.rb` holds them
there, so they move with the shipped files rather than ageing beside them. The digest and the RubyGems version beside it
are that one build's own, because a gem carries the packaging tool's stamp as well as its content: the same commit
built under another RubyGems answers another digest, which is why the release states the digest its own build printed
and the draft comparison reads that.

Its file modes come from the commit. A gem carries the mode of every file it holds, and the modes a working copy
carries are the umask of whoever made it. So the same commit built in a clone whose files only their owner can read
answers a different digest for byte-identical content. The digest a release states is therefore one that any checkout
of that commit answers. `gem build` in a working copy is a different build, and a file it writes names another digest.
A maintainer who rebuilds with it and reports a mismatch is reporting the modes of their own directory. A gem also
carries the RubyGems version that packaged it, which the build prints beside the digest, so `--gem-file` hands the draft
comparison the file the draft carries and a mismatch between two tools is reported as two tools rather than as a wrong
file.

The owner of this gem decides when to push, because a published version is public and permanent. The file that gets
pushed is the draft's own asset, which is the file the comparison above has just read:

```sh
$ gh release download v2.1.0 --pattern 'system-2.1.0.gem'
$ gem push system-2.1.0.gem
```

A file built beside it comes from the working copy, and the working copy can differ from the commit being reviewed.

`gem yank system -v 2.1.0` within the hour of a push is the only undo. Past that window a published version cannot be
pushed again, so a mistake in one is answered by the next version.

What RubyGems then serves is read back, and its size and digest are held against the figures the release page states:

```sh
$ ruby script/published_gem.rb --version 2.1.0 --digest SHA256 --bytes N
```

or the `published.yml` dispatch, which runs the same reading on Linux and macOS and exits non-zero when the served file
differs from those figures.
