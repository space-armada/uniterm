# Saving over a link fails as if the file were missing

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-24
**Purpose:** Save Screenshot As, and the other saves through a save panel, write the file the person chose. A failed
write names the file and keeps the earlier one (`spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md:83-86`, and the
doc comment at `Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift:3-4`).
**Reach:** a person who keeps a link in a save folder, types or picks its name in the save panel, and presses Replace.
Reproduced that way in the app on 2026-12-29, under "Repro".
**Estimate:** medium; needs-design. The behavior is settled under "Decided 2026-12-31". A second reading found five
pieces the triage missed: what `seen(at:)` records for a link to a missing name, links that appear after the look,
where the owner check runs, a shared home for the folder resolution, and a link that cannot be read. It also left one
choice open, how to read a link's owner on a network volume. See "Critique 2026-12-31".

## Observed

A save whose chosen name is a symbolic link fails. The alert reads "“probelink.png” could not be saved. The file
“probelink.png” doesn’t exist. Any earlier file of that name is unchanged." The file is there. The link and its target
stay as they were.

This holds for a link to a file, to a file in another folder, to a folder, and to a name that is not there.

A map saved again to its own file is not affected, since the map resolves the link first.

## Cause

`FileReplacement.writeSynchronously` in `Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift` passes the
chosen path to `replaceItemAt` (line 258). That call fails on a link with Cocoa error 4, no such file. The checks before
it pass, since `Stamp` looks at the link itself and the link has not changed.

Screenshots, canvas exports, saved tab files, and map Save As all pass the save panel's URL to it unresolved.

The save lock already follows links (`TargetLocks.followingLinks`). The write does not.

## Repro

Reproduced on 2026-12-29 in the test VM, with temporary tests that were removed afterwards.

- In the app: make a link to a file. Choose File > Save Screenshot As, type the link's name in the system's save panel,
  and press Replace. The alert above appears. The panel returned the link's own path.
- In a package test: `FileReplacement.writeSynchronously` over `seen(at:)` of each of the four kinds of link failed
  the same way, and left no temporary file.

Canvas export, saved tab files, and map Save As were traced, not run.

Checked again on 2026-12-30 with a standalone Swift script on the host. `replaceItemAt` over a link to a file, to a
folder, and to a missing name each failed with Cocoa error 4. `FileReplacement.swift` has not changed since the
reproduction above.

## Related records

None of these decides what a save through a save panel does with a link.

- `spec/proposals/UTERM-016-map-pin-editing.md:279-283` records a review fix for "a save replaced a symlink with a plain
  file". It is about a map's save.
- `spec/proposals/UTERM-089-folder-and-file-lookups-run-in-a-helper-uniterm-can-end.md:1867-1869`, a run best guess, says
  a map save "writes where the path's links lead, as before". It is about the map's own file.
- `spec/proposals/UTERM-003-janet-scripting.md:518-520` has the command installer replace a link picked in its save
  panel. The installer makes a link there, and does not write through `FileReplacement`.

## Is it a bug?

Yes. A user who keeps a link in a save folder, such as one into a synced or dotfiles folder, cannot save over it. They
agreed to Replace, and then read that the file does not exist. Nothing says that the link is the cause or what to do.

No doc, comment, or test says that a save over a link is refused. The case for leaving it is that nothing is lost: the
failure keeps both the link and its target. That makes the failure safe. It does not make the message true, or the
refusal intended, since the error is Foundation's and no uniterm check raised it.

## Fix

It needs a design call.

1. Follow the link and write the file it leads to. The link stays. A map saved to its own file does this
   (`testSaveThroughASymlinkKeepsTheLink`), and UTERM-016's Decision Log records "a save replaced a symlink with a plain
   file" as a defect that a review fixed. The cost: the panel's Replace question named the link, and the file written may
   be in another folder. A link that someone else planted in a shared folder can then aim a save at a file of the
   user's.
2. Replace the link itself with the new file. The write stays where the user chose it. The link is lost, and the file it
   led to stays as it was.
3. Keep refusing, and say that the name is a link and to choose another. Nothing is written anywhere unexpected, and a
   user cannot save over a link.

With choice 1, these follow:

- `seen(at:)` and the comparisons must look at the file the link leads to. Otherwise the Replace agreement and the
  change check cover only the link, and another program's change to the target is overwritten.
- A link to a folder is refused, by the rule that no write takes a folder's place. The comment on `FileReplacement` that
  says such a link "is a link and not a folder" changes with it.
- A link to a missing name either creates that file or is refused.

## Files a fix would touch

`AtomicFile/FileReplacement.swift`, `AtomicFile/TargetLocks.swift` for the shared link following, and
`Tests/AtomicFileTests`.

## Critique 2026-12-30

A second reading upheld the report, and found no recorded decision on any of its calls. It corrects one line above.

"Is it a bug?" says no test asserts that a save over a link is refused. One does, for a link to a folder.
`testALinkToAFolderLeavesTheFolderAndTheLink`, at line 576 of
`Packages/UnitermKit/Tests/AtomicFileTests/FileReplacementTests.swift`, requires every write over such a link to fail
and the link to stay. Its comment says the system refuses to put a file in such a link's place. So the refusal is
intended for a link to a folder, and only there. The false message is a bug there too. A link to a file, and a link to
a missing name, have no such contract.

That adds a design call. When the choice is to replace the link, a link to a folder is either replaced too, which
breaks that test, or left refused. Following links may change the test's `isFolder` assertion as well.

Two parts of any fix have one answer, and this file did not name them:

- A link that loops is refused with a true message. `TargetLocks.followingLinks`, at lines 88-102, stops after 32 links
  and returns a link.
- When the link is followed, the temporary file sits beside the target and not beside the link, since the target may be
  on another volume. `FileReplacement.swift`, line 232, places it today.

The callers that pass a save panel's URL without resolving it are `ScreenshotService.swift`, lines 415-417,
`CanvasApplet+Export.swift`, lines 55-60, `BrowserApplet+SaveTabs.swift`, lines 150 and 177, and `performSaveAs` in
`MapViewerApplet.swift`. `Stamp` uses `lstat`, at line 94 of `FileReplacement.swift`, so the earlier checks pass and
`replaceItemAt` at line 258 is what fails.

[A map save can aim at another save's staged file](20261228-a-map-save-can-aim-at-another-saves-staged-file.md) asks
for the same shared link following.

A map's own Save already follows a link, as `MapPinEditingTests.swift`, line 1306, asserts, and UTERM-016, line 281,
lists a replaced symlink as a defect. Both cover a map's own file only.

## Decided 2026-12-31

The user answered on 2026-12-31: a save follows a link the user owns. It writes the file the link leads to and keeps
the link, and creates that file when it is missing. A link that another user owns is refused with a clear message, so
a link planted in a shared folder cannot aim a save elsewhere. A link to a folder stays refused.

No design call is left open here. A map's own Save follows every link today, since "Find a map's save file by reading
links, never by its reported name". Whether it takes the same ownership check was not asked.

## Triage 2026-12-31

Still a bug. A host script built from the current `AtomicFile` and `PathNames` sources wrote over `seen(at:)` of a link
to a file, to a folder, and to a missing name. All three failed with Cocoa error 4.

These follow from the decision and have one answer each:

- Every link in a chain is checked, not only the first. Otherwise a user's link to another user's link still aims the
  save. Only links at the file's name are checked. Folder links earlier in the path are followed as they are today, and
  several of the system's own belong to root.
- A link that root owns belongs to another user, so it is refused.
- The check and the follow happen in `FileReplacement`, which every save panel caller uses. A map's own Save passes a
  path whose links are already followed, so it behaves as it does today.
- What `seen(at:)` records covers where the links lead. A link pointed elsewhere after the Replace question is a changed
  target, even when nothing is at the new place.
- The folder of the followed path is resolved by the file system before the temporary file is placed beside the target,
  as `MapOnDisk.writtenURL` does, since a `..` in a link's text must not be dropped as text.
- A link into a folder that is not there fails with a true message. No folder is made.
- `testALinkToAFolderLeavesTheFolderAndTheLink` keeps requiring the refusal. Its `isFolder` assertion and comment change
  if the stamp follows the link.

The fix touches `AtomicFile/FileReplacement.swift`, `AtomicFile/LinkFollowing.swift`, and `Tests/AtomicFileTests`. A
test cannot make a link that another user owns, so the owner to compare with has to be passed in.

## Critique 2026-12-31

A second reading of the code upheld the report and the ten decisions in "Triage 2026-12-31". It ran no save. It found
the pieces below, which the triage did not name. Each has one answer except the last, so the fix was not built in the
sweep that found them.

- A link to a missing name must not look like a free name. `Expected.nothing` carries no location, and `.file(stamp)`
  treats a missing target as a name to take, at `FileReplacement.swift`, lines 289 and 319. Map Save As skips a second
  question when the look returns `.nothing`, near `MapViewerApplet.swift`, line 2438. So a link retargeted to a missing
  name after the panel closes would either be followed with no question, or be refused in a loop with no limit. What
  `seen(at:)` returns must record the link and where it leads, even when the target is missing. `.nothing` means no
  entry at the name. A Save As test covers it.
- `.nothing` and `.bytes` keep refusing a link that appears after the look, as today. A write follows a link only when
  its expectation recorded one. A map's own Save passes a followed path with those expectations, so it stays as it is
  only under this rule.
- The owner check runs before the temporary file is made, and again under the lock. The temporary file sits beside
  the target, so a check only under the lock would first place the contents in a folder another user chose. The
  followed path used for the temporary file, the lock, and the replacement is one value.
- The folder resolution in `MapOnDisk.writtenURL` moves into `AtomicFile`, and the map calls it there, since
  `AtomicFile` cannot call the map viewer. This adds `MapViewerApplet/MapDiskRead.swift` to the files.
- A link that cannot be read gets its own refusal. A link of mode 0 fails `open(O_SYMLINK)` and `readlink` with
  `EACCES`, and `followingLinks` treats it as the end of the chain, so the save would still show the false "doesn't
  exist" message.
- A link into a missing folder needs an explicit check. Foundation's own error there names the temporary file.
- Open choice: some network volumes may refuse to open a link that `readlink` can read. Not checked on SMB or NFS.
  The options are a fallback of `lstat`, `readlink`, `lstat` with an unchanged identity and change time, or a test on
  a share first.

Left as it is, and worth saying in the fix's note: a folder link earlier in the path is followed without an owner
check, as a path typed in the panel is today. On a volume that reports every file as the user's own, owners cannot be
told apart.

Text in `FileReplacement.swift` that the fix makes false: line 23, "A link to a folder is a link and not a folder";
line 90, "a link as itself"; line 118, "A link to a folder is not one"; and the doc comments on `seen(at:)` and on
both `writeSynchronously` functions.

Not asked, and not part of this fix: after a Save As over a link, a map's later plain Saves take the map's own path,
which has no owner check.

## Decided 2026-12-31, on a volume that will not open a link

The user answered on 2026-12-31: where a volume refuses to open a link, the save falls back to reading the link's
owner and its target without opening it, and checks that the link did not change in between. Whether SMB or NFS
refuses the open is checked on a share when the fix is built. No design call is left open. The pieces in "Critique
2026-12-31" each have one answer.

## Fix note 2026-12-31

A save over a link the user owns writes the file the link leads to and keeps the link. It creates that file when it is
missing. A save over a link is refused, with a message that says why, when any link in the chain belongs to another
user, when the chain never ends, when a link cannot be read, when it leads into a folder that is not there, or when it
leads to a folder, a pipe, a socket, or a device. A link or target that changes after the Replace question is left
alone, and Save As over a map asks again.

Files, under `Packages/UnitermKit`:

- `Sources/AtomicFile/LinkedTarget.swift`, new: following a link, its owner check, and the refusals.
- `Sources/AtomicFile/FileReplacement.swift`: `seen(at:)` records a link, and the write goes to where it leads.
- `Sources/AtomicFile/LinkFollowing.swift`: the folder resolution the map had.
- `Sources/MapViewerApplet/MapDiskRead.swift` and `MapViewerApplet.swift`: they call that resolution, and a map's save
  treats a link that could not be followed as a file it has not read.
- `Tests/AtomicFileTests/LinkedTargetTests.swift`, new, `FileReplacementTests.swift`, and
  `Tests/MapViewerAppletTests/MapSaveRaceTests.swift`.

A link is opened to read its owner and text together. Where a volume refuses the open, they are read by name, and the
link's identity, change time, and owner must be the same before and after. Whether SMB or NFS refuses the open was not
checked on a share. The tests say the refusal themselves.

A folder link earlier in the path is followed with no owner check, as a path typed in the panel is. On a volume that
reports every file as the user's own, owners cannot be told apart. A map's own Save follows every link, as before, and
that includes its later Saves after a Save As over a link.

Added 2026-12-31: a map's saves now check the link's owner, by the decision below, which replaces the last two
sentences above. A Save of a map whose path is a link is refused when a link of the chain belongs to another user,
with the message other saves give and no question first. The file and the link stay as they are, and the map keeps
its unsaved edits. A link pointed elsewhere during a save is a changed file.

## Decided 2026-12-31, after the fix, on a map's later saves

The user answered on 2026-12-31: a map's saves check the owner of a link as other saves do. A link in the chain that
another user owns is refused with the reason. It is built as a change of its own after the fix.
