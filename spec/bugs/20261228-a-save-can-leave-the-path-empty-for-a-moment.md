# A save can leave the path empty for a moment, even when saves take turns

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** a save of a file a person chose is atomic, so the file is whole, old or new, per the doc comment at
`Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift:3-4`,
`spec/proposals/UTERM-016-map-pin-editing.md:168`, and `spec/proposals/UTERM-091-read-and-write-files-in-helpers.md:133-137`
(decided by the user, 2026-12-28)
**Reach:** a person who saves over an existing file, such as a map Save in place, a screenshot, saved tabs, or a canvas
export, while another program opens that file. A program that reloads the file when it changes opens it right at the
save. No real program was seen to hit it.
**Estimate:** small; needs-design. "Decided 2026-12-31" settles the call, and the drive checks it asked for are done.
A second reading found three things the plan leaves out: which attributes the new file takes from the old one, what
the write check does when `access` fails for another reason, and a regression test that fails every time. The first
reads the user's "other metadata" more narrowly, so it is the user's to settle. The gap stays on an SMB share, with
either call. See "Triage 2026-12-31" and "Critique 2026-12-31".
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

## Critique 2026-12-30

A second reading upheld the report. It found no contract that allows the path to be absent, and no recorded decision
on how to replace the file. "`replaceItemAt` stays", in the bug about three saves to one path, is a fix note.

The better source for the purpose is `spec/proposals/UTERM-091-read-and-write-files-in-helpers.md`, lines 133-137,
decided by the user on 2026-12-28: a file is "always whole. It is the old version or the new one." The doc comment in
`FileReplacement.swift` promises only that a crash or a failed write leaves the old file whole.

A scratch probe on the host, macOS 27.0, 40 seconds a method with 7 threads running `lstat`:

| Replace with | Saves | Absent |
|---|---|---|
| `replaceItemAt` | 79,391 | 19 |
| `renamex_np` with `RENAME_SWAP` | 212,356 | 48 |
| `rename(2)` | 266,198 | 0 |

So a swap is no way out. Only `rename(2)` kept the path present.

The design call the triage above leaves out: `rename(2)` replaces targets that `replaceItemAt` refuses. On the same host:

| Target | `replaceItemAt` | `copyfile`, set the time, `rename(2)` |
|---|---|---|
| Mode 444 | refused, errno 13 | replaced |
| A link to a file | refused, Cocoa error 4 | the link replaced by a file |
| Mode 000 | refused | refused, by `copyfile` with errno 13 |
| Locked with `uchg` | refused | refused, by `utimes` with errno 1 |

Option 1 as written therefore picks an answer for two other open bugs without saying so. It replaces a file the user
cannot write, which is one option of
[a save is refused for a file the user cannot write](20261228-a-save-is-refused-for-a-file-the-user-cannot-write-in-a-writable-folder.md).
It replaces a link, which is one option of
[saving over a link](20261224-saving-over-a-link-fails-as-if-the-file-were-missing.md). A fix here keeps both refusals
with checks of its own, and leaves those calls to their bugs. No test covers either today.
`FileReplacementTests.swift`, line 345, covers mode 000, and line 576 covers a link to a folder. The fix adds tests for
mode 444 and for a link to a file.

Smaller parts, each with one answer:

- Copy the metadata before the last `isStill` look, at line 257, so a late change of permissions is still caught.
- The hidden flag is kept, where `replaceItemAt` clears it. That matches the doc comment's "keeps its permissions and
  other metadata".
- What a failed copy of metadata does on a volume that lacks it has to be settled in the fix.

The size is still small, with the checks and the tests. The critic recommends `rename(2)` with copied metadata and both
refusals kept. Not checked: macOS 26.6.2, SMB, ExFAT, owner and group, resource forks, and a file whose access list
denies the change.

## Decided 2026-12-31

The user answered on 2026-12-31: a save replaces the file by a rename. The new file takes the old one's permissions and
other metadata, and one `rename(2)` puts it in place. A file the user cannot write stays refused by a check of
uniterm's own. A link follows the user's answer in
[saving over a link](20261224-saving-over-a-link-fails-as-if-the-file-were-missing.md). Network and ExFAT drives are
checked before it is built.

No design call is left open here.

## Triage 2026-12-31

Still a bug. A host program built from the `AtomicFile` sources at `HEAD` saved for 30 seconds beside 7 threads running
`lstat`, on macOS 27.0. The path was absent 5 times in 775 saves. With `copyfile` and `rename(2)` it was never absent.
No test covers it.

### The drive checks

ExFAT, on a disk image on the host: the path was never absent, with either call. The metadata copy and the rename
worked.

SMB, in a test VM on macOS 26.6.2, with a temporary package test in a scratch clone. The server and the mount were the
same machine.

- `lstat` never found the path absent. `open` did, with both calls: 19 and 36 times in 156 and 159 saves with
  `replaceItemAt`, and 29 and 17 times in 153 and 138 saves with `rename(2)`. With no saves it never did. So the fix
  does not close the gap on a share, and does not widen it. The cause was not traced, and no remedy was tried.
- `access(path, W_OK)` agreed with an `open` for writing. It allowed the user's own 644 file and a server user's 666
  file, and refused with `EACCES` another user's 644 and 444 files. This answers the check left open in
  [the refused save](20261228-a-save-is-refused-for-a-file-the-user-cannot-write-in-a-writable-folder.md). For a file
  just made on the server, the mount could answer `ENOENT` for a moment.
- A plain `rename(2)` replaced the 444 file and another user's 644 file. The check has to refuse them first.
- Both calls kept an extra attribute, and both lost the hidden flag and the server file's access list.

### What the fix has to do

Each of these has one answer under the decision. Probed on the host.

- Check `access(path, W_OK)` before anything is copied, and refuse `EACCES` and `EPERM` with `NotWritable`. A locked or
  append-only file answers `EPERM`. Copying its flags onto the staged file leaves a file that cannot be renamed or
  removed.
- Keep refusing a link, as today.
  [Saving over a link](20261224-saving-over-a-link-fails-as-if-the-file-were-missing.md) changes that. `rename(2)` alone
  would replace the link with a file.
- A failed metadata copy fails the save. It failed for a file whose access list denies `readattr`, `readextattr`, or
  `readsecurity`, and for a mode 200 file. `replaceItemAt` refuses each of them today.
- Set the modification time before the access list goes on, or the list can forbid it. With `deny writeattr`,
  `utimes` after a whole copy failed with errno 13, and the file kept its old time.
- Give the new file the old one's access list and no more. In a folder with an inherited entry, `copyfile` added that
  entry to a file that did not have it.
- Copy before the last `isStill` look, as "Critique 2026-12-30" says.

A rename with a copy keeps the hidden flag, the resource fork, and the Finder information, which `replaceItemAt` drops.
It kept a group other than the folder's. A file that denies delete stays refused, and its staged file is still left, as
[filed](20261230-a-failed-save-over-a-file-that-denies-delete-leaves-its-staged-file.md).

Not checked: a compressed file, a file of a group the user is not in, a document identifier, and an SMB server that is
not macOS.

The fix touches `AtomicFile/FileReplacement.swift`, `Tests/AtomicFileTests/FileReplacementTests.swift`, and the lines in
UTERM-016 and UTERM-054 that name `replaceItemAt`. The gap on a share stays open after it.

## Critique 2026-12-31

A second reading upheld the report, and saw the gap again on this Mac: with the flush skipped and 7 `lstat` threads,
the path was absent 4 times in 24,000 saves. With 1 thread it was never absent in 24,000. The evidence that `rename`
is clean is the earlier runs, 0 in 770,657 and 0 in 266,198. The "0 in 200" above shows little, since about 1.3
absences were expected at the rate beside it. Its probes are in the sweep's scratch folder and are not kept.

Three things the plan in "Triage 2026-12-31" leaves out.

Which attributes the new file takes. `replaceItemAt` drops the attributes the system ties to the old contents. A
plain copy of all metadata carries them onto the new contents:

| On the old file | `replaceItemAt` today | A copy of all metadata |
|---|---|---|
| `com.apple.TextEncoding` | dropped | kept |
| An attribute flagged as tied to the contents, or as never kept | dropped | kept |
| The resource fork and Finder information | dropped | kept |
| `com.apple.quarantine` | dropped | kept |
| An ordinary attribute | kept | kept |

A file written as UTF-16 through Foundation carries the encoding tag. Replaced with UTF-8 text, it reads back as
"café https://example.com" after `replaceItemAt`, and as garbled text after the copy, through
`String(contentsOf:usedEncoding:)`. In uniterm that takes an export or a Save As over such a file. It is a defect
today's code does not have. So the resource fork and Finder information being kept, which the section above lists as
a gain, is not one. The critique's recommendation: after the copy, remove from the staged file each attribute for
which `xattr_preserve_for_intent(name, XATTR_OPERATION_INTENT_SAVE)` returns 0, before the access list goes on. That
keeps what `replaceItemAt` keeps today, and leaves the hidden flag as the one difference. It reads "other metadata"
in the user's answer more narrowly than the triage did, so it goes to the user.

The write check. Refusing only `EACCES` and `EPERM` lets some files through. In the SMB run's log, for another user's
644 and 444 files, `access` answered errno 2, an open for writing answered errno 13, and the copy and the rename then
replaced the other user's file. That is what the 2026-12-31 answer forbids. Whether the `lstat` in `compare` hides it
inside `FileReplacement` was not ruled out. The recommendation: replace only when `access` answers 0. `EACCES` and
`EPERM` give `NotWritable`. Any other error fails the save with that error and keeps the old file. The link check
comes before `access`, which follows links.

The regression test. A loop of `lstat` calls can pass on broken code and costs about 20 seconds for 99 percent
confidence. A seam exists: `writeSynchronously` takes `overClaim:`. With the replacement of an existing file routed
through it, a test passes its own closure and asserts that it is called exactly once, that the target still holds the
old bytes at that moment, that the staged file already holds the new bytes and the old mode, and that an `EIO` from
the closure fails the save with the old file kept and nothing left over. It fails every time on today's code, which
never calls the closure. It pins the fix, not the race. The counts above are the evidence for the race.

For whoever builds it.

- `rename(2)` of a file over a folder fails with `EISDIR`, which becomes `FolderThere`. That closes the gap the comment
  at `FileReplacement.swift`, lines 22-24, calls "not covered".
- A pipe, a socket, or a device agreed to in the save panel is refused before the copy with `NotAFile`. Otherwise
  `access` answers 0 and the copy fails with errno 45.
- A rename can report failure after it moved the file. `move` handles that at lines 436-437, and the new rename shares
  the check.
- Text the fix makes false: the comment at lines 319-323, "A save that works is never refused here, since this is
  asked only after one failed", and the comment on the test of a link to a folder, "The system refuses".
- Tests to add: an attribute tied to the contents is dropped, an ordinary attribute and the hidden flag are kept, and
  the modification time is the save's.
- Records. UTERM-054, lines 83-86, is decision text in an `implemented` proposal. It takes the marker "Changed by the
  user on 2026-12-31; see Decision Log." and a Decision Log entry of that date. UTERM-016, line 176, is an As built
  line that was true when it shipped, and stays.
- The gap on an SMB share needs a home of its own once this file closes.

## Decided 2026-12-31, on attributes and the write check

The user answered on 2026-12-31:

- The new file takes what `replaceItemAt` gives it today. The mode, the group, the access list, and ordinary
  attributes carry over. The attributes the system ties to the old contents are dropped, the text-encoding tag, the
  quarantine flag, and the resource fork among them.
- The save goes ahead only when the write check says yes. A plain no gives the `NotWritable` message. Any other answer
  fails the save with that error, and the old file stays.

No design call is left open. The gap on an SMB share stays with either call, and needs a bug of its own when this one
closes.

## Fix note, 2026-12-31

`FileReplacement` replaces an existing file by one `rename(2)` of the staged file over it. The new
`Packages/UnitermKit/Sources/AtomicFile/CarriedMetadata.swift` first puts on the staged file what `replaceItemAt` gave
the new file. On the host, macOS 27.0, that was the mode, the group when the user is in it, the old access list and no
other, the creation time, the `UF_TRACKED` flag, and each attribute that `xattr_preserve_for_intent` keeps for a save.
The hidden flag is cleared, as `replaceItemAt` cleared it. This follows "takes what `replaceItemAt` gives it today"
over the line in "Critique 2026-12-31" that keeps the flag.

The write check is `access(path, W_OK)`. The other changes are in `FileReplacement.swift`, with tests in
`Packages/UnitermKit/Tests/AtomicFileTests/ReplacedFileTests.swift` and `FileReplacementTests.swift`, and a Decision Log
entry in UTERM-054.

What a user sees change:

- A program that opens a file on a local drive during a save finds the old file or the new one.
- A pipe, a socket, or a device that a person agrees to replace is refused as not a file.
- A folder that takes the name after the last look is refused as a folder.
- A save succeeds in a folder whose inherited entries forbid changing or deleting the files made in it, when the old
  file has no such entry.

The gap on an SMB share stays, as
[a save on an SMB share](20261231-a-save-on-an-smb-share-can-leave-the-file-unopenable-for-a-moment.md) records.
The new code was not run against a share. A compressed file, a real document identifier, and a system attribute such as
`com.apple.macl` set by macOS itself were not checked.

2026-12-31, later: a save now keeps the hidden flag. `CarriedMetadata.swift` sets `UF_HIDDEN` on the staged file when
the old file has it, in the same best-effort call as `UF_TRACKED`, so a volume that refuses the flag does not fail the
save. The flag also covers a file hidden by the Finder's invisible bit in `com.apple.FinderInfo`: on macOS 27.0 the
file system set `UF_HIDDEN` when that bit was set. The attribute itself is still dropped.

## Decided 2026-12-31, after the fix, on the hidden flag

The user answered on 2026-12-31: a save keeps the old file's hidden flag. This departs from "what `replaceItemAt`
gives it today" for this flag alone. It is built as a change of its own after the fix.
