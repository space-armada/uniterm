# A skipped test resets a flaky-test streak

**Status:** open
**Purpose:** `make ci-waiting-evidence` reports each counted entry's streak of clean CI runs and says FIRED at 3N, and
only a failed test or one that started and never finished breaks it, per `spec/flaky-tests.md` lines 12-19 and 32-37 and
the docstring of `scripts/flaky-clean-runs.py` lines 21-23
**Reach:** unproven. The one path is a person or a `/work-queue` run that runs `make ci-waiting-evidence` after a CI
attempt in which a test of an entry under "Potential" with a Count line skipped. No such skip has been shown. See
"Triage, 2026-12-31".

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

## Critique 2026-12-30

A second reading confirmed the fault and did not find anyone who meets it. The estimate is removed until the reach is
shown. The bug stays open.

The fault is real. `outcomes` on a log with a `started` line and then a `skipped` line returns `started`, and `count`
resets the streak, at lines 309-311 of `scripts/flaky-clean-runs.py`. No doc, ADR, or test asserts that reset.

The paths traced for the reach:

- The skip the `Reach:` line names came from a runner that started no WebKit GPU process. The commit it cites, "Start a
  WebKit GPU process on every fullscreen test page", fixed that on 2026-12-21. Each page now makes a WebGL context, at
  lines 49-55 of `UITests/BrowserFullscreenUITests.swift`, and this test's `closerOpener` and `closer` pages do too, at
  lines 130-133 and 165-168.
- In the cached logs under `.build/ci-waiting-evidence`, the counted test has 109 starts, 105 passes, 4 failures, and
  no skip. The text "WebKit runs no GPU process" appears in none.
- No test with a Count line has a `skipped` line in the cache.
- The tests that do skip, `testAPausedPageShowsACardAndResumeClearsIt` among them, are not named in
  `spec/flaky-tests.md`. Their skips reach no streak.
- `UITests/UnitermUITestCase.swift`, line 309, skips when uniterm.app is absent. Whether CI can cause that was not
  traced.

Two things would show the reach: a runner that starts no GPU process in spite of the WebGL context, or a Count line on
a test that skips. The second is plausible, since `testAPausedPage...` passes in some logs and skips in others.

Not checked: logs GitHub would not serve, and runs outside the cache.

When it is fixed, the triage's answers hold: a skip is neutral, a skip beside a failure or a cut-off still breaks the
streak, no output line is added, and line 312 has to require that every test passed. One point is missing. Lines 24-26
and 38-39 of `spec/flaky-tests.md` count any attempt with a `started` line toward N, so a skipped attempt would raise N
and the target of 3N. The new rule line has to say that such an attempt does not count, since a skip gives the flake no
full trial. The line fills a gap in a definition recorded as autonomous, in UTERM-045 at lines 100-112 and 396-398, and
changes no existing bullet.

## Triage, 2026-12-31

The fault still reproduces. A fixture that drives `count` with a `started` line and a `skipped` line for one test ends
with streak 0 and "a test started and never finished". The same fixture with a `passed` line ends with streak 1.

Nobody is shown to meet it, so this replaces the reach that "Who hits it" describes.

- "Move six flaky-test entries to Fixed after their clean CI runs" moved the fullscreen entry to "Fixed".
  `parse_entries` reads Count lines under "Potential" only, so the script no longer counts
  `testAPageThatClosesInFullscreenWhileTheAppIsHiddenCrashesNothing`.
- The Count lines still under "Potential" name one test each in `DataViewerUITests`, `DataAsideLoadTests`,
  `DocumentHelperTests`, and `ScriptReplLimitsTests`. The three package test files hold no `XCTSkip`. The cached logs
  show no skip of any of the four.
- `DataViewerUITests` can skip through `UnitermUITestCase` when uniterm.app is not beside the test runner. No cached
  log holds that message.
- The cached logs under `.build/ci-waiting-evidence/flaky` show skips of 63 tests. `spec/flaky-tests.md` names none of
  their methods.

A Count line on a test that skips would show the reach. So would a skip of one of the four counted tests in CI. The
answers on the fix in "Critique 2026-12-30" still hold.
