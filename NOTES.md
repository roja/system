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

* All tests pass
* RuboCop passes
* Documentation coverage is 100%
* Changes committed and pushed

### Deploying

```sh
$ gem build system.gemspec
$ gem push system-VERSION.gem
```
