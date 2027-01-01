# A program's map edit during the cookie write after a quit is approved may be lost with no question

**Status:** open
**Observed:** 2026-12-31, by a reviewer of the unsaved question's hold during a bug sweep
**Validation:** not confirmed. Read in the code, and not run. Whether anything else refuses edits during that wait,
and how long the wait lasts, were not checked
**Purpose:** a quit never drops unsaved work without asking, and a program's edits are refused while the user is
asked, per ADR-15 C3, `spec/adr/ADR-15-program-actions.md`, line 28.
**Reach:** unproven; a program with the power to command a map pane that sends an edit in the short wait between the
quit's approval and the app's exit.

## Observed

By the code, after `shouldQuit()` returns true, `AppDelegate` awaits `writeCookies()` before it replies, at
`App/AppDelegate.swift`, lines 1116-1119. The hold on program edits has ended by then. A map edit accepted in that
wait would be lost when the app exits, with no unsaved question.

## Repro

Not run. A test that holds the cookie write and sends `add-pin` during it would show whether the edit is accepted.

## Fix

Not chosen. Either the hold lasts until the reply, or the edit is refused once the quit is approved. The first check
is whether the wait can be reached at all.
