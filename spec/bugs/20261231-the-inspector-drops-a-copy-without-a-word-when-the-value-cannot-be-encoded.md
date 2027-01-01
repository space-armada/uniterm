# The inspector drops a Copy without a word when the value cannot be encoded

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-31, while every place that copies was made to report a failed clipboard write
**Purpose:** a Copy that does not land says so, per the user's answer of 2026-12-31 in
`20261230-three-clipboard-writes-say-they-copied-when-the-write-failed.md`.
**Reach:** the press that ends silently is reachable through the code's own types: any undo-only part whose JSON
encode throws. No applet was found to produce such a part in normal use. See "Reach check".

## Observed

`InspectorCopier.copy`, in `Packages/UnitermKit/Sources/WindowKit/InspectorCopier.swift`, awaits `render(value)`.
When `render` returns nil, the press ends with no write and no notice. The other two ways a Copy can fail there, a
failed write and a clipboard that changed while the value was read, each post a warning.

## Reach check

Traced on 2026-12-31. `InspectorCopier` has one caller, `PaneInspectorController`, which passes no `render`, so the
default runs `InspectorCopier.text(of:)` on a detached task.

- The task reads only the value it was given. A pane that closed meanwhile does not change it. No disk or remote read
  runs. Nothing cancels the detached task.
- A closed inspector ends the press at `guard let self`, not with a nil text.
- `.text`, `.note`, and `.bytes` always give a string.
- `.undo` gave nil when `AppletUndoState.json()` threw. `AppletUndoState` takes any `Encodable`, so the type allows
  it. A test gives it `Double.nan` and gets nil through the real render.
- `.json` never gave nil. A failed encode gave an empty string, which was written over the clipboard and counted as a
  copy.

No producer was found to meet either case:

- The browser, terminal, data viewer, and file explorer undo parts hold strings, integers, booleans, data, and JSON
  values made from those.
- An image viewer record's one fraction is a file's modification time, made from two integers.
- A map's region is checked for finite numbers when it is made.
- A canvas scene's numbers pass the command schema's bounds.
- A text viewer anchor's numbers come from a script or a program, where a number that is not finite has no way in, or
  from `PDFView.currentDestination`. PDFKit was not checked for whether it can return such a point.
- The JSON decoder's nesting limit needs a value far deeper than any of these parts.

## Fix

A Copy of a value that has no JSON form now posts "The value could not be copied. It could not be written as JSON."
and leaves the clipboard as it was. A press that a later one replaced stays silent.
`InspectorText.copyText(of:)` returns nil for such a JSON value instead of an empty string.

The state was not made unrepresentable, since an `Encodable` part can always throw.

Files changed, under `Packages/UnitermKit`:

- `Sources/WindowKit/InspectorCopier.swift`
- `Sources/WindowKit/InspectorText.swift`
- `Tests/WindowKitTests/InspectorCopierTests.swift`
