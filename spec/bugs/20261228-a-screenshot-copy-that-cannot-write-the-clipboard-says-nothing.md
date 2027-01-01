# A screenshot copy that cannot write the clipboard says nothing

**Status:** accepted 2026-12-31. The fix is chosen under "Decided 2026-12-31" and is not built.
**Purpose:** Copy Screenshot puts a PNG of the pane or tab on the general pasteboard, and a status message says it did,
per `spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md:83` and `:1219`
**Reach:** a user who runs Copy Screenshot while another program writes the clipboard between uniterm's `clearContents`
and `setData`. Apple documents that `setData(_:forType:)` answers false when pasteboard ownership changed. The window
is narrow, and nobody has seen it happen
**Estimate:** small; two decisions the triage did not judge: which clipboard count the held and pending copies move to
after a failed write, and which message a write that lost the clipboard to another program gets. The critic gives one
answer for each. See "Critique 2026-12-30"

## Observed

By the code, when the pasteboard refuses the PNG, a Copy Screenshot has already cleared the clipboard. The user loses
what was there, and no message says that the copy failed.

## Expected

A warning, as every other failed screenshot posts. `practices/error-handling.md` in the coding standards asks for
feedback on every error path.

## Cause

`write(_:)` in `Packages/UnitermKit/Sources/WindowKit/Screenshots/ScreenshotService.swift` returns without a word when
`writePNG` answers false, after `clearContents`.

## Fix

Post a warning there. The `writePNG` seam in `ScreenshotCommandTests` can drive the failure.

## Triage, 2026-12-30

Confirmed by tracing, with nothing built or run. `write(_:)` at `ScreenshotService.swift:341-346` clears the pasteboard,
and on a false answer moves the turns and returns. It calls neither `skipped` nor `written`, and
`MainWindowController+Screenshots.swift:77-88` passes no other callback.

Apple's page for `setData(_:forType:)` gives false only for changed ownership, and an exception for any other error.
So in the documented case the clipboard holds the other writer's content afterwards, not nothing.

No ADR, and no Decision Log entry found under `spec/proposals/`, covers what a failed clipboard write says.
`UTERM-054:1215-1217`, under an entry marked autonomous, says a held Copy writes when the later one failed. The fix note
in `bugs/20261223-a-slow-screenshot-copy-may-overwrite-a-newer-clipboard.md:76-77` says a failed write of uniterm's own
does not count as a clipboard change. `ScreenshotCommandTests.swift:477-524` asserts that the other Copy still writes.
This fix keeps all three.

### Fix

- Give `deliverCopy` and `HeldCopy` a `failed` callback beside `skipped`, and call it from the guard.
- Post a warning: "The screenshot of “NAME” could not be copied." It is the second sentence of the terminal's message for
  the same failed write, at `TerminalApplet.swift:2085`. The first, "Nothing was copied.", is left out because an earlier
  held Copy can write right after this warning.
- Files: `Screenshots/ScreenshotService.swift`, `MainWindowController+Screenshots.swift`,
  `ScreenshotCommandTests.swift`, and `ScreenshotSaveTests.swift`, which calls `deliverCopy` at line 363.
- Regression test: a `ScreenshotCommandTests` case that fails the next write through `writePNG` and expects the warning.

## Critique 2026-12-30

A second reading upheld the report, and found that the fix above keeps a fault. It names two decisions the triage did
not judge. Each has one answer by the critic's reading, and nobody has confirmed either.

The reach is narrow and real. A probe with two processes on a private pasteboard had the second process write between
`clearContents` and `setData`. `setData` answered false in 2 of 2 runs, and the other program's text stayed. The probe
forced the timing. Nothing shows it happening in the app.

The first decision is which change count the held and pending copies move to. `write(_:)` in
`WindowKit/Screenshots/ScreenshotService.swift` calls `moveTurns(from: found, to: pasteboard.changeCount)`, so it reads
the count again after the failure. In the probe `clearContents` returned 1 and the later count was 2, which belongs to
the other program. `moveTurns` then marks the held and pending copies as current at that count. A held Copy passes the
check at the top of `write(_:)` and overwrites what the other program just copied. That is the loss that
[a slow screenshot copy may overwrite a newer clipboard](20261223-a-slow-screenshot-copy-may-overwrite-a-newer-clipboard.md)
fixed. The answer is to keep the count that `clearContents()` returns, and pass that to `moveTurns`.

The second decision is which message the documented failure gets. When the count after the failure differs from the one
the clear returned, another program took the clipboard. The existing `skipped` callback fits that: its text, "Nothing
was copied. The clipboard changed while…", gives the real cause. The new `failed` callback and the sentence above are
for the case that is left, a false answer with the count unchanged.

By reading, the three recorded behaviors the triage lists survive both changes. The fake at lines 75-82 of
`ScreenshotCommandTests.swift` never moves the count, so the tests at lines 477-524 keep passing and cannot catch the
fault. The fix adds a case whose fake writes text to the pasteboard and answers false.

The triage's three decisions hold for the case that is left. Leaving out "Nothing was copied." is right, since a held
Copy can still write.

Not checked: Apple's page for `setData`, and a failure of `setData` with no change of ownership.

## Decided 2026-12-31

The user answered on 2026-12-31: a failed write warns, by its cause. When another program took the clipboard, the
existing "Nothing was copied. The clipboard changed…" warning shows. Otherwise a new warning says that the screenshot
could not be copied. A waiting copy never overwrites what the other program copied, so the held and pending copies move
to the count the clear returned.

No design call is left open here.
