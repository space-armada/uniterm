# The test of a file of marks after a restore fails in the package suite

**Status:** open
**Observed:** 2026-12-31, in a bug sweep's baseline run of every package test in the test VM
**Validation:** seen once, in a full run. Not run alone or a second time, so whether it fails every time is not known
**Purpose:** the test catches a restore that switches the token filter off or leaves a program's marks in force, per
its doc comment in `Packages/UnitermKit/Tests/TerminalSurfaceTests/TerminalCommandTests.swift`, lines 757-758.
**Reach:** anyone who runs the package tests on this branch, and the CI job of a pull request whose plan names
`TerminalSurfaceTests`.

## Observed

`TerminalCommandTests.testAFileOfMarksChangesNothingAfterARestore` failed in a run of 9,421 package tests. Every other
test passed. The two assertions at lines 771 and 772 failed:

```text
TerminalCommandTests.swift:771: XCTAssertEqual failed: ("Optional([Optional(3), Optional(0), nil])") is not equal to
("Optional([Optional(3), nil, Optional(0), nil])")
TerminalCommandTests.swift:772: XCTAssertEqual failed: ("Optional([finished, finished, prompt])") is not equal to
("Optional([finished, prompt, finished, prompt])")
```

The test expects four visible commands: the restored command, the new session's login lines, the `cat`, and the
prompt. The run showed three. The entry for the login lines, with no exit code and the state `prompt`, was missing.
The two assertions before them passed, so the `cat` ran and its output was right.

## Cause

Not known. The commit "Show a restored terminal tab's saved output before the new session's own" last changed this
test. Whether the entry for the login lines depends on timing, such as when the shell's first prompt mark arrives, has
not been checked.

## Repro

```sh
make test-package-changed BASE=upstream/main
```

Expected: every test passes. Actual, once: the failure above. To run the test alone in the VM:

```sh
scripts/run-ui-tests-in-vm.sh test-package-select PACKAGE_TESTS='TerminalCommandTests/testAFileOfMarksChangesNothingAfterARestore'
```

## Fix

Not chosen. Find first whether the test fails alone, and whether it fails every time. A test that fails only sometimes
follows the rules in `spec/flaky-tests.md`.
