# Three clipboard writes say they copied when the write failed

**Status:** open
**Observed:** 2026-12-30, by reading the code beside the screenshot copy that fails with no word
**Purpose:** a clipboard write puts the text on the clipboard, and reports success only when it did. A script's write
that fails raises an error, per the `uniterm/write-clipboard` docstring at
`Packages/UnitermKit/Sources/CJanet/uniterm_janet.c:2673-2676`. The value popover's Copy button turns to "Copied", per
`ValuePopover.copyValue` and `DataViewerViewTests.swift:330-332`. The inspector's Copy puts the field's value on the
pasteboard, per `spec/proposals/UTERM-048-pane-inspector.md:486`
**Reach:** a person who presses Copy, or a script or driver that writes the clipboard, while a second writer takes the
clipboard between `clearContents` and `setString`. The second writer can be a `pbcopy` in a pane, another app, or a
clipboard synced from another device. Two writers at once is normal use. The window is narrow, and nobody has seen it
happen in the app
**Estimate:** medium; needs-design. Open: what each place says, whether a script's or driver's write reports the
failure, and whether the message depends on the cause. See "Triage, 2026-12-31"

## Observed

Three places clear the pasteboard, write a string, and drop the write's answer:

- `copyValue` in `DataViewerApplet/ValuePopover.swift`, lines 124-128, sets the button's title to "Copied".
- `InspectorCopier.swift`, lines 54-56, adds one to `written`. Only tests read that count. The panel says nothing about
  a Copy, whether it worked or not.
- `writeText` in `PasteboardClipboard.swift`, lines 17-20, returns nothing. A script's write answers ok
  (`ScriptConsent.swift:1408-1411`), and so does a driver's (`MainWindowController+Exec.swift:1133-1135`).

A fourth place has the same fault, and says nothing either way. `store` in `TerminalSurface/GhosttySurfaceView.swift`,
lines 891-894, serves the terminal's own copies and a program's OSC 52 write. The comment at line 854 says a copy the
user made always lands.

When another program takes the clipboard between the clear and the write, `setString` answers false. The other program's
content stays, and uniterm's text never lands. The person would have lost the old content to that program anyway. The
harm is that uniterm, or a script, goes on as if the clipboard holds uniterm's text.

## Repro

None in the app. With the same AppKit calls, on a pasteboard with a name of its own:

1. One process runs `clearContents` and then `setString` in a loop, with a random pause between tries.
2. A second process does the same with other text, about 40 times a second.

Expected: each write lands, or says that it failed. Measured: `setString` answers false in some tries, and none of the
three places reads that answer.

## Fix

Each place reads the answer of `setString` and reports a failure. The calls to settle are under "Triage, 2026-12-31".

[A screenshot copy that cannot write the clipboard says nothing](20261228-a-screenshot-copy-that-cannot-write-the-clipboard-says-nothing.md)
is the same fault in Copy Screenshot. The terminal's command copy already reports it, at line 2085 of
`TerminalApplet.swift`.

## Triage, 2026-12-31

The bug is in the code. uniterm was not built or run.

A two-process probe wrote strings at random times with no forced order. The general clipboard was not touched.

| Text size | Rival | Tries | Failed | Clear returned one more, count then moved | Clear returned two or more over |
|---|---|---|---|---|---|
| 100 bytes | none | 2124 | 0 | 0 | 0 |
| 100 bytes | yes | 2106 | 49 | 21 | 28 |
| 1 MB | none | 2029 | 0 | 0 | 0 |
| 1 MB | yes | 1958 | 91 | 49 | 42 |

The rival's rate is far above normal use, so these counts do not say how often a user meets this.

About half of the failures had the rival's change already in the count `clearContents` returned. That count cannot name
a rival. uniterm's own clear moves the count by one, so a place that needs the cause compares the count after the
failure with the count before the clear plus one.

On reach, the screenshot bug's file calls the same window reached, and this file called it unproven. The first reading
is the one the tracking rule supports. It counts two requests at once as normal use, and it asks for the person and the
steps, not for a sighting in the app. The false answer comes from the real pasteboard server between two real processes,
not from a fake.

### Open design calls

1. What each place says. The popover has only its button's title. The inspector panel has no place for a message today.
   The terminal's two copies have no message for a failed write. Recommended: each says that the text could not be
   copied, and the popover's button does not turn to "Copied".
2. Whether a script's and a driver's write report the failure. Recommended: yes, as `:failed`, which the docstring
   already describes and both wires can carry. The docstring also says a failed write "leaves the clipboard as it was".
   That cannot hold here, since uniterm has cleared it and another program has written it. The sentence needs that case.
3. Whether the message names the cause. The user's answer of 2026-12-31 in the screenshot bug chose a message for each
   cause, for screenshots only. Recommended: the same here, read from the count before the clear.

No retry is proposed. A second write would overwrite what the other program had just copied.

### Files a fix would touch

- `WindowKit/PasteboardClipboard.swift`, `ScriptHost/ScriptClipboard.swift`, `ScriptHost/ScriptConsent.swift`,
  `WindowKit/MainWindowController+Exec.swift`, and `CJanet/uniterm_janet.c` for the docstring
- `DataViewerApplet/ValuePopover.swift`
- `WindowKit/InspectorCopier.swift` and `WindowKit/PaneInspectorController.swift`
- `TerminalSurface/GhosttySurfaceView.swift`, and what carries its event to a message
- Tests for each, with a seam that makes a write answer false. One shared writer would hold that seam. No module that
  `TerminalSurface` and `DataViewerApplet` both use today is an obvious home for it.
