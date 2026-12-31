# A save can leave the path empty for a moment, even when saves take turns

**Status:** open
**Purpose:** a save of a file a person chose is atomic, so the file is whole, old or new, per the doc comment at
`Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift:3-4`,
`spec/proposals/UTERM-016-map-pin-editing.md:168`, and `spec/proposals/UTERM-091-read-and-write-files-in-helpers.md:133-137`
(decided by the user, 2026-12-28)
**Reach:** a person who saves over an existing file, such as a map Save in place, a screenshot, saved tabs, or a canvas
export, while another program opens that file. A program that reloads the file when it changes opens it right at the
save. No real program was seen to hit it.
**Estimate:** small; one open design decision, how to replace the file. See "Triage on 2026-12-30".
**Observed:** 2026-12-28, while fixing [three saves to one path](20261222-three-saves-to-one-path-at-once-can-fail-one-of-them.md)

## Observed

A thread that only runs `lstat` on a path sometimes finds nothing there while uniterm replaces the file. It happens even
when no two writes run at once.

| Writers | Saves | Looks | Absent |
|---|---|---|---|
| 8, taking turns | 116,218 | 44 million | 5 |
| 1, beside 7 more threads that look | 44,984 | 16 million | 2 |

No save failed in these runs. Triage of the older bug saw no absence with one writer over 160,000 saves, so it is rare.

## Expected

The path names a whole file at every moment, the old one or the new one. A program that opens the file during a save
should never be told that it does not exist.

## Cause

Not traced. `FileReplacement` in `Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift` replaces the file with
`FileManager.replaceItemAt`. In the same VM, `resolvingSymlinksInPath` gave no wrong name in 200,000 calls beside a
looping `rename(2)`, and 7 beside a looping `replaceItemAt`. That suggests the call and not the file system, but nobody
has looked for an absence beside `rename(2)`.

## Fix

First run the same `lstat` probe beside `rename(2)`. If the path is never absent there, the choice is a design call:

1. Replace with `rename(2)`, and copy the old file's permissions and other metadata by hand. `FileReplacement` promises
   to keep them, so a missed attribute would be a new bug.
2. Keep `replaceItemAt`, and say in its doc that a reader may briefly find nothing.

## Triage on 2026-12-30

Still a bug. `FileReplacement.swift:258` still calls `replaceItemAt` for an existing file. "Find a map's save file by
reading links, never by its reported name" did not change that write.

The first step under "Fix" is done, on macOS 27.0 (26A425) on the host, with a scratch Swift program that is not in the
repo. It was not run on 26.6.2. One writer replaced one file for 120 seconds while 7 threads ran `lstat` on it.

| Replace with | Saves | Looks | Absent |
|---|---|---|---|
| `replaceItemAt` | 301,062 | 139 million | 40 |
| `rename(2)` | 770,657 | 123 million | 0 |

So the absence comes from the call, and it happens on 27.0 too.

A second scratch program replaced a file that had mode 640, an extra attribute, an access list, the hidden flag, and old
creation and modification times.

| Metadata | `replaceItemAt` | `copyfile` with `COPYFILE_METADATA`, then `rename(2)` |
|---|---|---|
| Mode, extra attribute, access list, creation time | kept | kept |
| Hidden flag | cleared | kept |
| Modification time | time of the save | the old time, which is wrong for a save |

Not checked: owner and group, a locked file, resource forks, and SMB or ExFAT volumes.

### Decisions on record

No user answer, ADR, or Decision Log entry chooses between the two fixes below.

- `spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md:83-86`, a settled decision, says the save is swapped in with
  `replaceItemAt`. The choice its rationale credits to the user is Copy and Save as separate commands, not the call.
  The note on moving the write into `FileReplacement` (line 1210) is in an autonomous build entry (line 1204).
- `spec/proposals/UTERM-016-map-pin-editing.md:176` names `replaceItemAt` in an As built note.
- `spec/proposals/UTERM-091-read-and-write-files-in-helpers.md:145` says "The swap is one rename where the drive
  supports it", marked "new-proposal", for the future writing helper. Lines 219-221 leave the startup disk as it is
  today. Line 300 asks that saves in a helper keep a file's attributes "as they do today".
- No test asserts that the path may be absent. `FileReplacementTests.testReplacingKeepsTheFilesPermissions` holds the
  permissions across a replace.

### Estimate

Small. The change is in `FileReplacement.swift` and `FileReplacementTests.swift`, plus the two proposal lines that name
`replaceItemAt`.

One open decision, how to replace an existing file. The recommendation is the first.

1. Copy the old file's metadata to the new file, set its modification time to now, and `rename(2)` it over. The path
   was never absent in the probe. The list of what is copied becomes uniterm's to keep, and the items not checked above
   need checks first.
2. Keep `replaceItemAt` and document the gap. This withdraws the guarantee for a program that reads during a save.

A regression test would save many times while a second thread runs `lstat`. It can miss the bug on broken code, and
cannot fail on correct code. At the rate above, 50,000 saves would expect about 6 absences and take about 20 seconds.
