# The debugger's deadline test fails in a full package run, and passes alone

**Status:** open
**Validation:** not confirmed. It failed once in a full `make test-package` run and passed alone one minute later.
**Found:** 2026-12-10, in a bug sweep's baseline run
**Triaged:** 2026-12-10 (not reproducible; see investigation notes)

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

## Investigation notes

Triage on 2026-12-10. The failure did not reproduce.

- `caffeinate -dimsu make test-package-select PACKAGE_TESTS=DebuggerTests` passed all 15 tests. The deadline test took
  1.3 seconds.
- The full run is not parallel. `make test-package` runs `swift test` serially, so no other test class ran beside
  `DebuggerTests`. Earlier classes in the same process, such as `BrowserDebuggerTests`, had run first.
- The whole class ran slower in the full run than alone. The worker-before-validation test took 13.2 seconds against
  2.4. The step-pauses-again test took 5.2 against 0.5. The stopping test took 4.9 against 1.0. The at-once test took
  10.0 against 8.2.
- The failing test took 38.8 seconds. Its last wait is 20 seconds and its sleep is 0.6. So its earlier stages took
  about 18 seconds, where they take well under 1 second alone. The earlier stages passed, only slowly. The process or
  the machine was slow for the whole class, and the last wait then saw no pause for 20 seconds.
- Slowness alone does not explain the end. The page's `tick` runs every 50 ms. A breakpoint set on it should pause the
  page within a few ticks, even on a slow runner. Something else held back the pause.

Candidate causes, none confirmed:

- The second `setBreakpointByUrl` was refused, so a `breakpointFailed` notice arrived and no pause ever would. The
  first breakpoint's removal during recovery is sent only when its WebKit id was known. A late resolution could leave
  the old breakpoint in place and make the second set collide with it.
- The `dbg-on` command or the breakpoint command failed, and a `commandFailed` notice arrived.
- The page's timer stayed throttled or stopped after the resume.

The test's failure message names none of these. It prints only "debugging did not start again". The sibling wait at
`DebuggerTests.swift:258` prints `heard.notices`. This one does not.

## Fix that can be named now

Add tracing only. It cannot have a regression test that fails before it, since the cause is unknown.

- In `DebuggerTests.swift` line 291, make the failure message carry `heard.notices`, `heard.ends`,
  `heard.pauses.count` against `pauses`, `control.isDebugging`, and `control.breakpointCount`. A refused breakpoint
  then shows as a `breakpointFailed` notice with its reason. A failed `dbg-on` shows as `commandFailed`.
- In the same test, read `window.count` before and after the last wait. A count that did not move says the page timer
  stopped. A count that moved says the breakpoint never bound.
- Record the time each earlier stage took in the same message, so the 18 seconds before the last wait is named.

When the next sighting names the cause, fix the cause. The fix follows `spec/flaky-tests.md`.

## Tracing added

The test now fails with one message that carries the notices, the pause count against the count before re-enable, the
watch ends, `isDebugging`, the breakpoint count, the page's `count` before the last wait and after it, and the time each
stage took. A `breakpointFailed` or `commandFailed` notice names a refused breakpoint or command. A count that did not
move names a stopped timer. The entry in `spec/flaky-tests.md` says how to read each case.
