# The palette UI tests' wait for a new tab's prompt may pass on the first tab's prompt

**Status:** fixed 2026-12-10
**Fixed:** 2026-12-10. `openTab` takes the new tab's index and waits for that tab to read `selected` before it waits
for a prompt. From then on the terminal query can match only the new tab's view. `CommandPaletteUITests` passed with
the change, 22 tests. No test could fail first, since the race cannot be forced from the UI. The run pins the fix, not
the bug.
**Estimate:** small; no open design decisions. One file, `UITests/CommandPaletteUITests.swift`. See "Triage 2026-12-10". The 2026-12-10 sweep did not attempt the fix. No test can fail before it, and a sweep lands a fix only with one.
**Observed:** 2026-12-07, while diagnosing a failure of `CommandPaletteUITests.testAProgramTitleShowsNeutralizedAsATab`
**Validation:** not confirmed. Two runs show the helper returning in about 0.2 s. Which tab's text the query read was
not checked.

## Observed

`CommandPaletteUITests.openTab` types Cmd-T, then waits for the terminal's text to contain `"% "`. Its doc says it
"waits for its shell to show a prompt". In two test runs of one full `make test-app` run, the helper returned about
0.2 s after Cmd-T. A new shell rarely shows a prompt that fast. The query may have matched the first tab's terminal,
whose prompt was already on screen.

If so, the wait proves nothing about the new tab. A test that types right after it can type into a shell that is not
ready.

This did not cause the failure that led here. That failure had hardware keys in the terminal before the test typed. See
the 2026-12-07 sighting in `spec/flaky-tests.md`.

## Cause

`UITests/CommandPaletteUITests.swift:327`. The helper queries `mainWindow(in: app).textViews["terminal"]`. Every
terminal tab's view carries that identifier. Whether the query resolves to the new tab's view, or to the old one while
the new one is still being built, is not known.

## Triage 2026-12-10

Traced in the code. Not run, because UI tests may not run in a sweep.

- `GhosttySurfaceView.swift:78` sets the identifier `terminal` on every terminal view. A query by that identifier is
  not tied to one tab.
- `TerminalApplet.openTab` runs on the main thread after the Cmd-T event. Until it runs, the old tab's view is the only
  `terminal` view, and it shows a prompt. A poll that lands in that window passes.
- `refreshTabs` (`TerminalApplet.swift:1404`) hides the previous tab's view and selects the new tab in one step. A
  tab with no directory yet has no view until its directory check ends. So once `tab-N` reads `selected`, the query
  can match only the new tab's view, or nothing.
- The helper never checks the tab bar. So the first poll can pass on the old tab. That is consistent with the 0.2 s
  returns, but no run proved it.

Design decisions, all trivial.

- Which signal to wait on. Wait for `tab(index)` to read `selected`, as line 359 already does for a tab. Then keep the
  prompt wait. One option is clearly better: it keys on the new tab, and it adds no retry, longer wait, or weaker
  assertion.
- How the helper learns the index. Add an `index` parameter. The callers at lines 345, 376, 396, 428 and 429 know it,
  because each opens the next tab after the first.

The regression test pins the fix, not the bug. The race cannot be forced from the UI. The first-poll window is too
narrow to hit on demand.

## Repro

Not reproduced. To check it: in `openTab`, record the terminal's text when the wait returns, in a test whose first tab
holds a distinct marker line. Expected: the text is the new tab's, with no marker. A bug shows the marker.

## Fix

Wait on a signal that belongs to the new tab. The tab bar's `tab-1` element appearing and being selected is one. A
prompt in a terminal whose text lacks the first tab's marker is another. The fix follows `spec/flaky-tests.md`: no
retry, no longer wait, no weaker assertion.
