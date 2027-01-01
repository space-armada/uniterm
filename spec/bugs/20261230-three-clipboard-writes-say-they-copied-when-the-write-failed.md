# Three clipboard writes say they copied when the write failed

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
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

## Critique 2026-12-31

A second reading of the code and the probe's source upheld the report. It ran nothing. The size is large: the fix
crosses the data viewer, the window, the script host, the C shim, and the terminal, and it changes the public
`ScriptClipboard` protocol. It splits cleanly into the writer with the script's and the driver's writes, then the
popover, then the inspector, then the terminal.

One cause, two symptoms. The cause is an answer from `setString` that nobody reads.

Places that claim success when the write failed:

- The value popover. `DataViewerApplet/ValuePopover.swift`, lines 124-128, sets "Copied" whatever the write answered.
- A script's write. `ScriptHost/ScriptConsent.swift`, lines 1408-1411, returns `.ok`, against the docstring's "A
  failure raises a struct".
- A driver's write. `WindowKit/MainWindowController+Exec.swift`, lines 1133-1135, replies success.

Places that claim nothing and fail with no notice:

- The inspector. `WindowKit/InspectorCopier.swift`, lines 54-56. Its `written` reaches no UI.
- The terminal, for a copy the user made. `TerminalSurface/GhosttySurfaceView.swift`, lines 891-894.
- The terminal, for a program's OSC 52 write, at the same lines. This is the weakest of the six. No source promises
  anyone a report, and uniterm has no way to answer the program there.

So the title is wrong in its count and in "say they copied". A truer one: "Clipboard writes drop a failed answer, and
some say they copied".

The three decisions above stand. Additions:

- A failed write does not restore the clipboard. A restore would overwrite what the other program just copied, which
  is the loss ruled out for screenshots on 2026-12-31, and it would have to read every type before each write. The
  docstring's "leaves the clipboard as it was" stays true for the failures reported today, which stop before the
  clear. It gains the one new case: when the write itself fails, uniterm's text is not there, and the clipboard holds
  what another program put there, or nothing. The comment at `GhosttySurfaceView.swift`, line 854, which says a copy
  the user made always lands, needs the same correction.
- Naming the cause rests on the screenshot bug's pending override, which the user has not confirmed. The two are asked
  together. No write was seen to fail with no rival, so "could not be copied" is a fallback with no observed reach.
- `TerminalSurface/TerminalCommandCopier.swift`, lines 139-141, reports `.failed` whatever the cause. When the message
  names the cause, this place follows, or two copies in one terminal explain the same event differently. It already
  has a `.clipboardChanged` outcome and message.
- A missed decision: whether a failed OSC 52 write tells the user anything. The user did not press Copy there, so a
  warning would be about a program's act. It is asked apart from the user's own copy.
- A missed decision, and an addition to the scope: whether the inspector also speaks when it drops a Copy because the
  clipboard changed during the encode. It counts that in `dropped` and shows nothing. UTERM-048, lines 488-489,
  settles that it writes nothing, not that it says nothing. "No addition" is one of the answers.

For whoever builds it.

- One shared writer, and no shared message. The fault repeats because the result of AppKit's `setString` can be
  ignored with no warning from the compiler. A small writer that returns written, taken by another program, or
  failed, and whose result may not be discarded, turns a dropped answer into a warning. It holds the count rule and
  the test seam once. Each place keeps its own words. No existing module fits, so it is a small new target, which
  needs an entry in `scripts/ui-test-map.txt`.
- The popover never resets its title. After one good Copy, a second press that fails would still read "Copied" if the
  fix only skips setting it. The test covers a success and then a failure.
- A new "copy failed" event needs handling in `TerminalApplet/TerminalApplet.swift`, near line 1940, and in
  `ReplApplet/ReplApplet.swift`, near line 626.
- Not checked: uniterm never sets libghostty's `copy-on-select`. When the pinned version's default copies each
  selection to the general clipboard, the terminal's write also runs on a plain mouse selection, and a warning could
  show when the user pressed nothing. That is behavior inherited from the library, so it is raised with the user
  before the terminal's message is settled.

## Decided 2026-12-31

The user answered on 2026-12-31:

- The fix covers every place. No place shows "Copied" for a write that failed. Each says that the text could not be
  copied, or that another program took the clipboard. A script's write and a driver's write report the failure.
- A failed write does not restore the clipboard.
- The cause is told apart as the screenshot copy tells it: by the count before the clear plus one.
- A program's failed OSC 52 write shows the user a status message.
- The inspector also says so when it drops a Copy because the clipboard changed while it prepared the text.

Still to check before the terminal's message is built: whether the pinned libghostty copies each selection to the
general clipboard by default. If it does, a message could show when the user pressed nothing, and that inherited
behavior goes to the user as its own question.

## Fix note, 2026-12-31

Every place in "Critique 2026-12-31" now reads the write's answer. All of them write through `PasteboardTextWriter`, over
`PasteboardReplacement`, so the cause is read from the count before the clear plus one. Nothing restores the clipboard
and nothing writes twice.

- The value popover, also from a nested table, keeps "Copy" on its button and posts "The value could not be copied." or
  "Nothing was copied. The clipboard changed while the value was being copied."
- The pane inspector posts the same two to the window used last. It also posts "Nothing was copied. The clipboard changed
  while the value was being read." when it drops a Copy for that reason. A press a later press replaced stays silent.
- A copy the user made in a terminal or a REPL posts "The selection could not be copied." or "Nothing was copied. The
  clipboard changed while the selection was being copied." A program's OSC 52 write posts the same about "a program's
  text".
- A command copy that another program beat to the clipboard now says the clipboard changed.
- A script's write raises `:failed`, and a driver's write is answered with the error code `failed`.

The pinned libghostty does not copy on select on macOS: `copy-on-select` defaults to `none` there, in
`src/config/Config.zig` lines 2543-2546 of the pinned commit, and uniterm does not set it. So no message shows for a
selection alone.

Changed, under `Packages/UnitermKit`: `Package.swift`, `Sources/PasteboardWrite/PasteboardTextWriter.swift`,
`Sources/ScriptHost/ScriptClipboard.swift`, `Sources/ScriptHost/ScriptConsent.swift`, `Sources/CJanet/uniterm_janet.c`,
`Sources/WindowKit/PasteboardClipboard.swift`, `Sources/WindowKit/MainWindowController+Exec.swift`,
`Sources/WindowKit/InspectorCopier.swift`, `Sources/WindowKit/PaneInspectorController.swift`,
`Sources/DataViewerApplet/ValuePopover.swift`, `Sources/DataViewerApplet/DataViewerApplet.swift`,
`Sources/DataViewerApplet/NestedTable.swift`, `Sources/TerminalSurface/GhosttySurfaceView.swift`,
`Sources/TerminalSurface/TerminalCommandCopier.swift`, `Sources/TerminalSurface/TerminalSession.swift`,
`Sources/TerminalApplet/TerminalApplet.swift`, `Sources/ReplApplet/ReplApplet.swift`, and their tests. Also
`docs/scripting.md` and `docs/interface-guidelines.md`.

The tests stand in for the other program with a fake. No two-process run of the built fix was made.
