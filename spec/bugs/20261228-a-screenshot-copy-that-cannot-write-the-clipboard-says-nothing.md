# A screenshot copy that cannot write the clipboard says nothing

**Status:** open
**Purpose:** Copy Screenshot puts a PNG of the pane or tab on the general pasteboard, and a status message says it did,
per `spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md:83` and `:1219`
**Reach:** a user who runs Copy Screenshot while another program writes the clipboard between uniterm's `clearContents`
and `setData`. Apple documents that `setData(_:forType:)` answers false when pasteboard ownership changed. The window
is narrow, and nobody has seen it happen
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
