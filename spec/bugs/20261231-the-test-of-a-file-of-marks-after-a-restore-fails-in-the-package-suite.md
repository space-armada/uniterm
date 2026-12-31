# The test of a file of marks after a restore fails in the package suite

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-31, in a bug sweep's baseline run of every package test in the test VM
**Purpose:** the test catches a restore that switches the token filter off or leaves a program's marks in force, per
its doc comment in `Packages/UnitermKit/Tests/TerminalSurfaceTests/TerminalCommandTests.swift`, lines 757-758.
**Reach:** anyone who runs this test in the test VM, where `scripts/ui-test-vm-guest.sh` writes `~/.hushlogin` before
every run, or on an account whose home holds that file. Whether a CI runner is affected was not checked.
**Estimate:** small; no open design decisions. One test in one file.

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

The test expects an entry that exists only when something is written between the replayed text and the shell's first
prompt mark. In this test only `login` writes there, with its "Last login" line, and it writes nothing when the
account's home holds `.hushlogin`. The test does not allow for that.

The commit "Show a restored terminal tab's saved output before the new session's own" added the expectation, while the
VM still printed the line. The later commit "Keep the login time out of the UI-test VM's terminals" made the VM's guest
script write `.hushlogin`. The failure is not timing dependent. The product behaves correctly in both cases.

## Repro

```sh
scripts/run-ui-tests-in-vm.sh test-package-select PACKAGE_TESTS='TerminalCommandTests/testAFileOfMarksChangesNothingAfterARestore'
```

Expected: the test passes. Actual, 2026-12-31: the failure above, every time.

- Alone, as above: failed.
- With its class, 55 tests: this test failed and the other 54 passed.
- Alone, from a scratch copy of the checkout whose guest script removed `.hushlogin` instead of writing it: passed.

## Fix

The test now has `.zshrc` run `echo greeting` before the restore, so the entry for rows of no command exists with or
without `.hushlogin`. All four expected entries and every assertion are unchanged. Only
`Packages/UnitermKit/Tests/TerminalSurfaceTests/TerminalCommandTests.swift` changed, and the product behaves as before.

The test passed in the test VM with `.hushlogin`, and also from a scratch copy of the checkout whose guest script removed
the file.
