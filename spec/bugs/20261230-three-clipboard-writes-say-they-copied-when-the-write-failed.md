# Three clipboard writes say they copied when the write failed

**Status:** open
**Observed:** 2026-12-30, by reading the code beside the screenshot copy that fails with no word
**Validation:** read in the code. No failed write was run through any of the three
**Purpose:** a Copy puts the text on the clipboard and then says so. The value popover's button turns to "Copied", in
`Packages/UnitermKit/Sources/DataViewerApplet/ValuePopover.swift`, `copyValue`. The pane inspector counts the copy as
written, in `Packages/UnitermKit/Sources/WindowKit/InspectorCopier.swift`. No doc was found that says what a failed
write does
**Reach:** unproven; show that a write of text to the general pasteboard answers false in the app. A probe for the
screenshot bug forced it with a second process that wrote between `clearContents` and the write, in 2 of 2 runs. Nobody
has seen it happen without forcing the timing

## Observed

Three places clear the pasteboard, write a string, and drop the write's answer:

- `copyValue` in `DataViewerApplet/ValuePopover.swift`, lines 124-128, sets the button's title to "Copied".
- `InspectorCopier.swift`, lines 54-56, adds one to `written`.
- `writeText` in `PasteboardClipboard.swift`, lines 17-20, returns nothing, so a script's clipboard write cannot fail.

When another program takes the clipboard between the clear and the write, `setString` answers false. The person's old
clipboard content is already gone, the other program's content stays, and uniterm says the copy worked.

## Repro

None in the app. See `Reach:`.

## Fix

Not sized, since the reach is not shown. Each place would read the answer of `setString` and say that the copy failed.
What each one says, and whether a script's write reports a failure to the script, are design calls.

[A screenshot copy that cannot write the clipboard says nothing](20261228-a-screenshot-copy-that-cannot-write-the-clipboard-says-nothing.md)
is the same fault in Copy Screenshot, and the terminal's copy already reports it, at line 2085 of `TerminalApplet.swift`.
