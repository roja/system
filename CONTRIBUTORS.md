# Contributors

* Roja Buck <roja@arbia.co.uk>
* Ryan Scott Lewis <ryanscottlewis@lewis-software.com>

## Running the suite

`bundle exec rspec` runs the fast tier, which is the loop. It holds the examples of the library itself, prints the
summary and nothing for each example that passed, and answers in about eleven seconds where it took nearly two minutes
before the tier was split. A failing run prints the example, its message and its backtrace, so a red loop reads the
same as it always did.

The examples tagged `slow` start a child process to run this repository's own tooling, a check under `script/`, a gem
build, an install, so each costs seconds rather than milliseconds. Run them with:

    SPEC_TIERS=fast,slow bundle exec rspec

That is what every job in CI runs, and what a change to `script/`, to the gemspec or to the release procedure passes
before it opens a pull request. The filter applies to a file named on the command line as well, so reading one of those
files takes the same prefix:

    SPEC_TIERS=fast,slow bundle exec rspec spec/system/packaging_check_spec.rb

`--profile 20` names the slowest examples and `--format documentation` prints each example as it starts, which is what a
run that wedges is read for. The tag is declared and explained in `spec/spec_helper.rb`, and the quiet formatter it
selects is `spec/support/quiet_formatter.rb`.
