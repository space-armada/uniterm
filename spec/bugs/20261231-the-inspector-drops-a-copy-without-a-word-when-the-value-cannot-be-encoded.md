# The inspector drops a Copy without a word when the value cannot be encoded

**Status:** open
**Observed:** 2026-12-31, while every place that copies was made to report a failed clipboard write
**Validation:** not confirmed. Traced in the code, not run. Whether any value a user can select fails to encode is
not checked
**Purpose:** a Copy that does not land says so, per the user's answer of 2026-12-31 in
`20261230-three-clipboard-writes-say-they-copied-when-the-write-failed.md`.
**Reach:** unproven. A person who presses Copy in the pane inspector on a value that `render` cannot turn into text.

## Observed

`InspectorCopier.copy`, in `Packages/UnitermKit/Sources/WindowKit/InspectorCopier.swift`, awaits `render(value)`.
When `render` returns nil, the press ends with no write and no notice. The other two ways a Copy can fail there, a
failed write and a clipboard that changed while the value was read, each post a warning.

## Fix

Not designed. First check whether a value the inspector shows can fail to encode. If none can, this is unreachable.
