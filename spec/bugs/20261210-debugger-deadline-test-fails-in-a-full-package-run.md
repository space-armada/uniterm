# The debugger's deadline test fails in a full package run, and passes alone

**Status:** open
**Validation:** not confirmed. It failed once in a full `make test-package` run and passed alone one minute later.
**Found:** 2026-12-10, in a bug sweep's baseline run

## Observed

`caffeinate -dimsu make test-package` ran 6,894 tests on the commit "Split UTERM-062's queue row so only the user's
check stays queued". One failed:

```
Packages/UnitermKit/Tests/BrowserInspectorTests/DebuggerTests.swift:676: error:
-[BrowserInspectorTests.DebuggerTests testTheDeadlineResumesThePageAndARecurringBreakpointCannotPauseItAgain] :
XCTAssertTrue failed - debugging did not start again
Test Case '...' failed (38.848 seconds).
```

The failing assertion is the test's last wait, at `DebuggerTests.swift:291`. Everything before it passed. The deadline
resumed the page, the page ran, and `setBreakpoint` threw `.recovered`. Then the test called `enable()` and set a
breakpoint on the page's `tick` line. No pause arrived within the 20 seconds `expectUntil` allows. The page's script
calls `tick` every 50 ms.

The same test took 1.3 seconds when `DebuggerTests` ran alone right after, and passed.

`spec/flaky-tests.md` has no entry for this test.

## Repro

```
caffeinate -dimsu make test-package
```

Expected: `DebuggerTests` passes. Actual: the test above failed once, on 2026-12-10 at about 02:00 local time.

```
caffeinate -dimsu make test-package-select PACKAGE_TESTS=DebuggerTests
```

This passed, so the failure depends on the full run. Which earlier test or what load matters is unknown.

## Fix

Unknown until the cause is named. Two places to look:

- Whether `enable()` after a deadline recovery can return before the frontend is ready to take a breakpoint, so the
  breakpoint is set and never bound.
- Whether the page's timer was still throttled or stopped when the breakpoint was set, so `tick` never ran.

The fix follows `spec/flaky-tests.md`: never a retry, a longer wait, or a weaker assertion.
