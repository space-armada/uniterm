# A save is refused for a file the user cannot write, in a folder that allows a replace

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** Save writes the open file (`spec/proposals/UTERM-016-map-pin-editing.md:57`), and a failed write leaves
the old file whole "and says why" (line 168)
**Reach:** a person who saves over a file they may not write, in a folder they may write: their own file at mode 444, or
on a share another user's file at mode 644. A map Save gets there with no panel. A screenshot, a canvas export, and
saved tabs get there when the person picks such a file in the save panel. No report from a real user is recorded.
**Estimate:** small; no open design decisions. "Decided 2026-12-31" keeps the refusal and settles what it says. See
"Triage 2026-12-31".
**Observed:** 2026-12-28

## Observed

A map on a share belongs to another user, with mode 644, in a folder the mounted user may write. Save fails with "You
don't have permission to save the file". The edits stay on screen, marked as edited, and the file is unchanged.

A plain `rename` of a new file over the same target is allowed there. So the server permits the replace, and uniterm
does not make it. With mode 666, or with the file owned by the mounted user, the save works and writes every byte.

## Cause

`FileReplacement.writeSynchronously` in `Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift` swaps the new
file in with `FileManager.replaceItemAt`. That call fails with errno 13 when the target is not writable for the user.
`fs_usage` shows an `access_extended` on the target and no rename after it. A local file with mode 444, owned by the
user, is refused the same way.

The call is older than the drive turns for viewers' reads, and they did not change it. Every save that goes through
`FileReplacement` shares it: maps, screenshots, canvas exports, and saved tab files.

## Repro

In a VM, turn on macOS's SMB server and share a folder. Add a second user, mount the share as that user, and put a map
file there that another user owns, with mode 644. Open it, add a pin, and save.

## Fix

It needs a design call, since a file without write permission can be a file its owner wants kept:

1. Keep the refusal, and say in the message that the file is read-only for this user, with Save As as the way on.
2. Ask before replacing such a file, and replace it with a rename when the folder allows it. The new file then belongs
   to the saving user, and the old owner, ACL, and extended attributes are lost unless they are copied by hand.
3. Replace it without asking when the folder allows a rename. A file made read-only on purpose is then overwritten.

## Checked 2026-12-29: may be by design

**Is it a bug?** Probably not. The refusal reproduces, but a test asserts it for a locked file, and no doc or recorded
decision promises a save over a file the user cannot write.

Contract:

- `Packages/UnitermKit/Tests/AtomicFileTests/FileReplacementTests.swift:345`,
  `testAnUnreadableFileIsReplacedOnlyWhileItStaysAsSeen`. It fails with "replaced a locked file" when a mode 000 file is
  replaced, and expects the system's error to reach the caller. It does not cover mode 444 or another user's 644 file.
- `spec/proposals/UTERM-016-map-pin-editing.md:168`: "a failed write leaves the old file whole and says why".
  This holds.

Ran in the test VM, on the local disk, with temporary package tests that were removed afterwards:

- Refused with errno 13, file unchanged and no temporary file left: own file at mode 444 or 400, root's file at 644,
  own file with an ACL that denies write, and a file locked with `chflags uchg`.
- A plain `rename` over the same target worked for all of these but the locked one.
- Root's file at mode 666 saved. It then belonged to the saving user, so a replace already changes the owner today. The
  mode and an extended attribute survived.
- A map at mode 444: Save returns false, the tab stays edited, and an error says "“places.geojson” could not be
  saved: You don’t have permission to save the file “places.geojson” in the folder “...”."
- The test above passed.

Not run: the SMB server, and the screenshot, canvas export, and tab file saves. Those three were
traced to the same write.

For intended: the permission says this user may not write the file, and uniterm does not get around it. Nothing is lost,
and Save As writes the edits elsewhere. Against: the folder allows a rename, and some tools replace such a file that
way. The message is macOS's own. It names the folder and does not mention Save As. Neither point breaks a contract.

The refusal comes from inside `replaceItemAt`. uniterm has no check of its own for it. The commit "Key a file's save
lock by the name it was given" does not change this path.

## Triage on 2026-12-30

It still refuses, and the design call under "Fix" is open. The report was first reproduced in the test VM against
macOS's own SMB server, and on a local disk with a probe.

A scratch program, not in the repo, compiled today's `AtomicFile` sources and saved through `FileReplacement` on the
host, macOS 27.0:

| Target | `FileReplacement` | plain `rename(2)` over it | `access(path, W_OK)` |
|---|---|---|---|
| Mode 644, own | saved | replaced | 0 |
| Mode 444 | refused, errno 13 | replaced | errno 13 |
| Access list `deny write` | refused, errno 13 | replaced | errno 13 |
| Locked with `uchg` | refused, errno 13 | refused, errno 1 | errno 1 |
| Access list `deny delete` | refused, Cocoa error 513 | refused, errno 13 | 0 |

Not run: the SMB server again, another user's file, and macOS 26.6.2.

### By design?

"Checked 2026-12-29" above says it may be. This triage found no contract for the reported case:

- The test it cites, `FileReplacementTests.swift:345`, fails at line 364 when a mode 000 file is replaced. It guards a
  file the caller could not read, and its comment gives the refusal to the system. The reported files can be read, so
  their saves compare bytes and never take that path. Options 2 and 3 would leave it passing if they copy the old
  file's metadata first, since that copy fails for mode 000 (see "Critique 2026-12-30" in the bug linked below).
- No ADR, Decision Log entry, or user answer says such a file is to be kept. The UTERM-089 note at line 1320 of
  `spec/proposals/UTERM-089-folder-and-file-lookups-run-in-a-helper-uniterm-can-end.md` records the refusal as older
  than that work, and filed.

Keeping the refusal is still a sound answer. It is option 1, and choosing it is the user's call.

### The decision

The recommendation is option 1. uniterm checks the target itself, keeps the old file, and says in its own words that
this user may not write the file, with Save As as the way on. Today's message is macOS's, and it names the folder. The
new wording is part of the call.

- Option 2 lets the save through after a question. On a share, a replaced mode 644 file belongs to the saving user, so
  its old owner can no longer write it. A locked file and one with `deny delete` stay refused. A save that a program
  asked for needs its own answer.
- Option 3 overwrites, with no word, a file that was made read-only on purpose.

A writable file of another user already changes owner on a save today, as "Checked 2026-12-29" records.

### The bug about the path left empty

[A save can leave the path empty for a moment](20261228-a-save-can-leave-the-path-empty-for-a-moment.md) is fixed by
replacing with `rename(2)` instead of `replaceItemAt`. The refusal in this bug comes only from inside `replaceItemAt`,
so that change alone would be option 3 here. Its fix therefore adds a check that keeps the refusal, and leaves the
choice to this bug.

That check has to see more than the mode bits. In the table above, `access(path, W_OK)` refuses what `replaceItemAt`
refuses, except `deny delete`, where the rename itself fails. It was not tried on SMB or on another user's file, where
the server decides.

Under option 1, both can share the check: the path fix keeps today's message, and this bug gives the refusal its own
words. Under option 2 or 3, this bug changes what the check does. In either order, a change of the write call must not
decide this one by itself.

The change is in `FileReplacement.swift` and `FileReplacementTests.swift`. Option 2 also changes each caller.

## Critique 2026-12-30

A second reading upheld the report, narrowly. The refusal already keeps the old file whole. What fails the purpose is
the reason given. A scratch `replaceItemAt` over a mode 444 file on the host failed with Cocoa error 513 and the text
"You don't have permission to save the file “a444” in the folder “d”." The folder was writable. So the message points
at the wrong thing, and gives no way on.

It found no contract that makes the refusal intended. UTERM-054, lines 83-86, names `replaceItemAt`, and its rationale
credits the user with separate Copy and Save commands only.

On the wording, the triage above understates the call. "Save As" fits a map only. Screenshots, saved tabs, and canvas
exports reach the same error and have no Save As. `FileReplacement.swift`, lines 35 and 43, already says "Choose another
name", which fits all four.

One more design call, under the option that asks. Three callers, and a map's Save As, come from a save panel whose
Replace question the person has already answered. A plain map Save was never asked. Whether those callers ask again is
open. The map's conflict alert with Save As, Cancel, and Overwrite, at lines 3472-3483 of `MapViewerApplet.swift`, is
the pattern to reuse.

Two parts with one answer:

- Where the refusal is detected. A check with `access()` before the write could refuse a save that works today, when a
  share answers it wrongly, and it was not tried on SMB. While `replaceItemAt` stays, the fix rewords its failure
  instead. An unwritable folder fails earlier, at line 236.
- `spec/proposals/UTERM-091-read-and-write-files-in-helpers.md`, line 145, plans "one rename" for saves on other
  volumes, shares among them. That would pick the silent replace for the reported case. Whoever builds it has to keep
  the answer chosen here.

Keeping the refusal is a small change. Asking is a medium one.

Not checked: SMB, another user's file, macOS 26.6.2, and whether the system's save panel itself refuses a read-only
file. The reach of the three callers that use a panel depends on the last one.

## Decided 2026-12-31

The user answered on 2026-12-31: the save stays refused, in uniterm's own words. The old file is kept. The message says
that the user may not write this file, and to choose another name, which fits a map, a screenshot, saved tabs, and a
canvas export alike.

No design call is left open here.

## Triage 2026-12-31

Still a bug: the refusal stands, with macOS's words. A host probe on macOS 27.0 compiled the current `AtomicFile`
sources and saved through `FileReplacement`:

| Target | `access(path, W_OK)` | Save | Cocoa error, underlying code |
|---|---|---|---|
| Mode 444 | errno 13 | refused, old file kept | 513, 13 |
| Access list `deny write` | errno 13 | refused, old file kept | 513, 13 |
| Locked with `uchg` | errno 1 | refused, old file kept | 513, 13 |
| Access list `deny delete` | 0 | refused, old file kept | 513, 513 |

All four read "You don't have permission to save the file “name” in the folder “folder”."

These follow from the decision and have one answer each:

- While `replaceItemAt` stays, the check runs only after it fails. When `access(path, W_OK)` then answers `EACCES` or
  `EPERM`, the write fails with uniterm's error. A save that works today cannot be refused this way.
- The error is a type of its own, beside `FolderThere` and `NotAFile`, and not a `TargetChanged`, since asking again
  cannot help. Its text follows theirs: "You may not write this file, so nothing was replaced. Choose another name."
- A locked file gets the same words. A file refused only for `deny delete` may be written, so it keeps macOS's message.
  Its staged file is left behind, which is
  [filed on its own](20261230-a-failed-save-over-a-file-that-denies-delete-leaves-its-staged-file.md).
- No caller changes. Each shows the error's own text for any failure that is not a `TargetChanged`.

The fix touches `AtomicFile/FileReplacement.swift` and `Tests/AtomicFileTests/FileReplacementTests.swift`. In
`testAnUnreadableFileIsReplacedOnlyWhileItStaysAsSeen`, the mode 000 file now gets uniterm's error. The test still
passes, and its comment about the system's own error changes.

Not checked: whether `access()` also refuses another user's file on SMB. If it answers 0 there, the message stays
macOS's for the reported case. Check it on a share when building.

Two accepted fixes meet this one at the `replaceItemAt` call:

- [Saving over a link](20261224-saving-over-a-link-fails-as-if-the-file-were-missing.md) changes the path handed to
  that call, so both edit its line. The check here has to look at the followed path.
- [The path left empty](20261228-a-save-can-leave-the-path-empty-for-a-moment.md) replaces the call with `rename(2)`,
  which does not refuse these files. The check then moves before the rename and keeps this error.

## Fix note 2026-12-31

The save stays refused and the old file is kept. A map Save and Save As, a screenshot, a canvas export, and saved tabs
now say "You may not write this file, so nothing was replaced. Choose another name." The sentence is uniterm's wording
of the user's answer under "Decided 2026-12-31". Each caller puts its own words around it, and no caller changed.

The new words are used when the replacement fails with Cocoa error 513 and `access(path, W_OK)` then answers `EACCES`
or `EPERM`. A locked file and an append-only file get the same words by derivation from that rule. A file refused only
for `deny delete` may be written, so it keeps macOS's message, which still names the folder.

Changed:

- `Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift`
- `Packages/UnitermKit/Tests/AtomicFileTests/FileReplacementTests.swift`

`FileReplacementTests` ran in the test VM on the local disk. Before the fix, the cases for mode 444, an access list with
`deny write`, a `uchg` file, and the mode 000 file failed on the error's type. After it, all 33 tests pass. An
append-only file was not run.

Not checked: the reported case, another user's file on an SMB share, was not run. Whether `access()` refuses it there,
and so whether the new words show, is not known. If it answers 0, the message is still macOS's.
