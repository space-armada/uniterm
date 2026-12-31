# A skipped test resets a flaky-test streak

**Status:** open
**Purpose:** `make ci-waiting-evidence` reports each counted entry's streak of clean CI runs and says FIRED at 3N, and
only a failed test or one that started and never finished breaks it, per `spec/flaky-tests.md` lines 12-19 and 32-37 and
the docstring of `scripts/flaky-clean-runs.py` lines 21-23
**Reach:** a person or a `/work-queue` run that runs `make ci-waiting-evidence` after a CI attempt in which a test of a
counted entry skipped. `testAPageThatClosesInFullscreenWhileTheAppIsHiddenCrashesNothing` has a Count line and skips
through `launch` and `requireGPUProcess` (`UITests/BrowserFullscreenUITests.swift` lines 280 and 290-304) when a machine
starts no WebKit GPU process. The body of "Start a WebKit GPU process on every fullscreen test page" records a CI runner
that started none. No cached log shows this test skipping yet.
**Estimate:** small; no open design decisions

## Observed

`outcomes` in `scripts/flaky-clean-runs.py` reads `started`, `passed`, and `failed` lines only. A test that skips logs
`started` and then `skipped`, so its last word stays `started`. The count then reports "started and never finished" and
sets the streak back to 0.

## Who hits it

No entry has hit it yet. One entry with a Count line can: `BrowserFullscreenUITests` skips when WebKit starts no GPU
process, and its test
`testAPageThatClosesInFullscreenWhileTheAppIsHiddenCrashesNothing` has a Count line. Its cached runs held 39 passes, 4
failures, and no skip. `BrowserRemoteUITests.testAPausedPageShowsACardAndResumeClearsIt` has no Count line, and 44
cached logs of it read this way.

## Expected

A skip changes nothing. It is not a clean run, since a clean run needs every test to pass. It did finish, so it is not
a test that was cut off either. "Rule" in `spec/flaky-tests.md` does not name this case.

## Fix

Read `skipped` in `outcomes`, and treat a run with a skip and no failure as neutral. Add one line on it to "Rule" in
`spec/flaky-tests.md`. The regression test is one more counter case in `scripts/test-ci.sh`.

## Triage, 2026-12-30

Reproduced. `outcomes` on a log with a `started` line and then a `skipped` line for one test returns `started`, which
`count` treats as cut off. No VM run or build was needed.

A skip's treatment follows from "Rule" in `spec/flaky-tests.md`. A clean run needs every one of the entry's tests to
pass, so a skip is not clean. A skipped test finished and did not fail, so it breaks nothing. That leaves neutral. A
failed or cut-off test in the same attempt still breaks the streak.

Reading `skipped` alone is not enough. `count` adds to the streak when every test has some outcome, so a skip would then
count as clean. That branch has to require that every test passed. The docstring's "Neutral" line changes with it.

The "What a clean run is" decision, `spec/proposals/UTERM-045-settle-ui-test-input.md` lines 100-112 and 396-398, is
marked autonomous and does not name a skipped test. No ADR covers it, and no counter case in `scripts/test-ci.sh`
asserts the present behavior.

The cached logs on this day held 105 passes, 4 failures, and no skip for the fullscreen test, and 49 passes and 62 skips
for `testAPausedPageShowsACardAndResumeClearsIt`. These count log lines in the cache, not attempts since a fix.
