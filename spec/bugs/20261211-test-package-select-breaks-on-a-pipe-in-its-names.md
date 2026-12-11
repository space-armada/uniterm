# `make test-package-select` breaks when its names hold a pipe

**Status:** open
**Validation:** confirmed by a run on 2026-12-11. `make test-package-select PACKAGE_TESTS='A|B'` built, then exited 127
**Estimate:** small. One guard in the recipe, with no decision beyond its wording

## Observed

`make test-package-select PACKAGE_TESTS='OpenWithTests|RoutedOpenerTests'` builds the package, then exits 127. No test
runs. Names separated by spaces work.

## Cause

The recipe in `Makefile` adds one `--filter` for each word of `PACKAGE_TESTS`, and passes each word to the shell
unquoted:

    swift test --scratch-path ../../$(SWIFTPM_SCRATCH) $(foreach t,$(PACKAGE_TESTS),--filter $(t))

A `|` inside a word reaches the shell as a pipe. The shell runs the text after it as a command, which does not exist.
`swift test --filter` takes a regular expression, so `A|B` is a natural thing to try.

## Repro

1. Run `make test-package-select PACKAGE_TESTS='OpenWithTests|RoutedOpenerTests'`.
   Expected: both classes run, or the target refuses the value and says to separate names with spaces. Actual: exit
   127 after the build.

## Fix

Either works, and they differ only in what a pipe means:

- Refuse a value that holds a shell metacharacter, with a message that says to separate names with spaces.
- Quote each word, so a filter such as `A|B` reaches `swift test` as one regular expression.

`make test-app-select` takes its names the same way and is worth the same look.

Found on 2026-12-11, during UTERM-073 M2.
