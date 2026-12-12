# A failed async terminal test ends the whole test run

**Status:** open
**Validation:** confirmed under lldb on 2026-12-11. `xctest` exits normally with status 75. It is not a crash
**Estimate:** small to medium. The fix is a choice between two test patterns, across one class

## Observed

When an async test in `TerminalSessionIntegrationTests` fails, the `xctest` process exits with status 75 and prints no
summary. The tests after it in that run never run, and their results are lost.

This is what made the scrubbed-environment failure look like a silent exit, in
`20261127-terminal-test-exits-silently-under-make-select.md`.

## Cause

The class sets `continueAfterFailure = false`. In an async test, a failure with that setting ends the process instead
of ending the one test.

## Repro

1. Make any async test in `TerminalSessionIntegrationTests` fail, for example with an `XCTFail` at its start.
2. Run `make test-package-select PACKAGE_TESTS='TerminalSessionIntegrationTests'`.
   Expected: that test fails, and the rest of the class runs. Actual: the run ends at the failure with exit status 75
   and no summary.

## Fix

Stop relying on `continueAfterFailure = false` in the async tests of this class. Either works:

- Leave `continueAfterFailure` at its default, and end a test early with a thrown error where a later line would
  crash on a failed precondition.
- Keep the setting only in the synchronous tests that need it.

Other test classes that set `continueAfterFailure = false` and hold async tests are worth the same look.

Found on 2026-12-11, during UTERM-074 M1.
