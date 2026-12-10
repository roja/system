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

* `ruby script/release_check.rb` passes: the CHANGELOG's newest entry is the version about to be pushed, every
  `@since` and `@deprecated` names a version in it, and the version is above the last one published on RubyGems
* A new Ruby minor's cell in `.github/workflows/ci.yml` and the newest version in the README's support line move in
  the same land: the line states the range the matrix runs, and `spec/system/claims_spec.rb` holds both ends of it
* All tests pass
* RuboCop passes
* Documentation coverage is not measured here and no bar is claimed: no group of the `Gemfile` installs `yardstick`
  and no rake task applies it, and the tool's own command line reports its default rules rather than any set this
  project chooses. The YARD comments are reviewed by hand when the documentation is the question.
* Changes committed and pushed

### Deploying

```sh
$ gem build system.gemspec
$ gem push system-VERSION.gem
```
