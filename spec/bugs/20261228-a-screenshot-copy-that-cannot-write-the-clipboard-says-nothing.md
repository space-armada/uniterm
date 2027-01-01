# A screenshot copy that cannot write the clipboard says nothing

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** Copy Screenshot puts a PNG of the pane or tab on the general pasteboard, and a status message says it did,
per `spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md:83` and `:1219`
**Reach:** a user who runs Copy Screenshot while a second writer, such as a `pbcopy` in a pane, another app, or a
clipboard synced from another device, takes the clipboard between uniterm's `clearContents` and `setData`. Two writers
at once is normal use. The window is narrow, and nobody has seen it happen without forcing the timing. No path is shown
to a failed write that no other program caused
**Estimate:** small; no open design decisions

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

## Triage, 2026-12-31

The bug is still in the code. `write(_:)` at `ScreenshotService.swift:333-353` returns from a false write with no
callback, and reads the count again for `moveTurns`. A two-process probe on a uniquely named pasteboard had the second
process write after the first cleared it. The first write answered false, the count went from 1 to 2, and the other
text stayed, for PNG data and for a string. uniterm was not built or run.

The decision above settles the count and the message for each cause. What it does not name has one answer each:

- The cause is read from the count. `setData` returns only a Bool, so a count that differs from the one
  `clearContents` returned is the sign that another program took the clipboard.
- The new warning reads "The screenshot of “NAME” could not be copied.", after `TerminalApplet.swift:2085`. It leaves out
  "Nothing was copied.", since an earlier held Copy can still write.

The files are the four under "Fix" above. The tests need two fakes: one that answers false and leaves the count, and one
that writes text to the test pasteboard and answers false, with a held Copy that must leave that text.

[Three clipboard writes say they copied when the write failed](20261230-three-clipboard-writes-say-they-copied-when-the-write-failed.md)
is the same fault in other code. This fix does not touch its three places.

## Critique 2026-12-31

A second reading upheld the report. It ran two processes against a pasteboard with a name of its own, at random times
with no forced order. The general clipboard was not touched, and uniterm was not run. With a rival writing about 40
times a second, 70 of about 2,700 writes failed. With no rival, none of 1,422 did. "Traced, never seen" still holds for
the app.

The mechanism under "Decided 2026-12-31" rests on a premise that is false. It assumes that `clearContents()` returns
uniterm's own count, so that a rival always shows as a later count. When the rival clears before the call returns, the
returned count already holds the rival's change. Of the 70 failures, with the count read before the clear:

| PNG size | The clear returned one more, and the count then moved | The clear returned two more, and the count then stayed |
|---|---|---|
| 0.5 MB | 21 | 16 |
| 14 MB | 17 | 16 |

In all 70 the pasteboard held the rival's text and no PNG. In the second column, 32 of the 70, the plan as decided
does two wrong things. It says "could not be copied" when another program took the clipboard. And it moves a held or
pending Copy to the rival's count, so that Copy passes the check at `ScreenshotService.swift`, line 336, and
overwrites what the other program copied, which the 2026-12-31 answer says must never happen. The second is traced
from the counts, and not run in uniterm.

The correction. uniterm's own clear moves the count by exactly one, as in all 1,422 runs with no rival. So the count
to use is the count before the clear plus one. Another program took the clipboard when the count after the failure
is not that. The held and pending copies always move to that count, which a rival's count never matches. The
outcomes the user chose stay as they are. Only the mechanism the answer names changes, so it is the user's to confirm.

The tests planned in "Triage, 2026-12-31" cannot catch this, since `writePNG` runs after the clear has returned. A
small seam for the clear lets a fake clear, write the rival's text, and return the new count. With a Copy held, the
text stays, the "taken by another program" warning is posted, and the "could not be copied" one is not.

Other points.

- No write was seen to fail with no rival, so the "could not be copied" branch has no observed reach. It stays, since
  the user asked for it and it leaves no silent path. The Reach line's last sentence needs correcting: the count can
  look unchanged against the returned count, and that is still a rival.
- A program's capture and a script's copy do not share this path. The only caller of `deliverCopy` is
  `MainWindowController+Screenshots.swift`, line 77.
- No helper is shared with `20261230-three-clipboard-writes-say-they-copied-when-the-write-failed.md` in this fix,
  since its messages are open design calls. That bug needs a note that the returned count cannot name a rival. The
  two files also judge the same reach differently, reached here and unproven there.
- Beside this bug: `GhosttySurfaceView.swift`, lines 891-894, also clears, writes a string, and drops the answer, and
  the sibling bug's three places do not include it. `TerminalCommandCopier.swift`, lines 139-141, reports any false
  write as "could not be copied", even when another program took the clipboard.

## Decided 2026-12-31, on the count

The user answered on 2026-12-31, after the measurement in "Critique 2026-12-31": the count to compare with, and to
move the held and pending copies to, is the count before the clear plus one. It replaces the count the clear returned,
which the earlier answer named. Every outcome chosen under "Decided 2026-12-31" stays. No design call is left open.

## Fix note, 2026-12-31

A Copy Screenshot whose write fails now says so. When another program took the clipboard, it posts "Nothing was
copied. The clipboard changed while the screenshot of “NAME” was being taken." Otherwise it posts "The screenshot of
“NAME” could not be copied." A held or pending Copy still writes after a failure of uniterm's own, and leaves what
another program wrote.

The cause is read from the count before the clear plus one, by `PasteboardReplacement` in a new module,
`PasteboardWrite`, which code outside the screenshot path can use.

Changed, under `Packages/UnitermKit`: `Package.swift`, `Sources/PasteboardWrite/PasteboardReplacement.swift`,
`Sources/WindowKit/Screenshots/ScreenshotService.swift`, `Sources/WindowKit/MainWindowController+Screenshots.swift`,
`Tests/WindowKitTests/ScreenshotCommandTests.swift`, and `Tests/WindowKitTests/ScreenshotSaveTests.swift`. Also
`scripts/ui-test-map.txt`.

The tests stand in for the other program with a fake. No two-process run of the built fix was made.
