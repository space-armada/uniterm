# Saving over a link fails as if the file were missing

**Status:** accepted 2026-12-31. The fix is chosen under "Decided 2026-12-31" and is not built.
**Observed:** 2026-12-24
**Purpose:** Save Screenshot As, and the other saves through a save panel, write the file the person chose. A failed
write names the file and keeps the earlier one (`spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md:83-86`, and the
doc comment at `Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift:3-4`).
**Reach:** a person who keeps a link in a save folder, types or picks its name in the save panel, and presses Replace.
Reproduced that way in the app on 2026-12-29, under "Repro".
**Estimate:** medium; no open design decisions. See "Decided 2026-12-31" and "Triage 2026-12-31".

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
