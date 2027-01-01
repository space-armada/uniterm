# A failed save over a file whose access list denies delete leaves its staged file behind

**Status:** open
**Observed:** 2026-12-30, on the host under macOS 27.0, by a scratch program that compiled the `AtomicFile` sources and
saved through `FileReplacement.writeSynchronously`
**Validation:** seen once on the host, with one save. Not run in the app, in a package test, or on macOS 26.6.2
**Purpose:** a save that fails leaves nothing behind and the old file whole, per the doc comment in
`Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift`, lines 210-211: "A failure removes the temporary file
and leaves the old file as it was."
**Reach:** unproven. No default of macOS was found that gives a file such an entry. A folder whose entry is inherited by
its files does, and someone has to set that up. No source read shows a person who saves into one. See "Triage
2026-12-31"

## Observed

The target had the access list entry `everyone deny delete`. The save failed with Cocoa error 513, and the old file was
unchanged. A hidden file named `.uniterm-<UUID>` stayed beside it. It carried the same access list, and `rm` on it
answered "Permission denied" until `chmod -N` removed the list.

Each failed save would likely leave another such file. Only one save was run.

## Cause

`replaceItemAt`, at line 267 of `FileReplacement.swift`, copies the old file's access list onto the staged file before
it swaps the two, and then fails. The `catch` at line 278 removes the staged file with `try? manager.removeItem`. The
copied entry now denies that removal too, and the `try?` drops the failure.

A plain `rename(2)` over such a file is refused as well, with errno 13.

## Repro

1. Make a file and give it the entry: `chmod +a "everyone deny delete" map.geojson`.
2. Save over it through `FileReplacement`, such as a map's Save.
3. List the folder with `ls -la`.

Expected: the save fails, and the folder holds the old file only.

Actual on the host: the save fails, and a `.uniterm-<UUID>` file stays.

## Fix

Not sized, since the reach is not shown. When it is, the fix has to remove the staged file even when it carries the
copied list, such as by clearing the list from the staged file before removing it, and has to report a staged file it
could not remove.

[A save can leave the path empty for a moment](20261228-a-save-can-leave-the-path-empty-for-a-moment.md) considers
copying the old file's metadata to the staged file and replacing with `rename(2)`. That copy would carry the same entry,
so that fix has to cover this case too. This was inferred and not run.

## Triage 2026-12-31

The bug reproduces. It is not shown that anyone meets it, so no fix is sized or written.

### Repro

A host program built from the `AtomicFile` and `PathNames` sources of the working tree, on macOS 27.0 (26A425). Those
sources had no uncommitted change.

| Case | Save | Staged file left |
|---|---|---|
| File with `everyone deny delete`, saved twice | refused both times, Cocoa error 513 | two, one a save |
| New file in a folder with `deny delete,file_inherit` | refused, Cocoa error 513, errno 13 | yes |
| File made inside such a folder, so it inherited the entry | refused, Cocoa error 513 | yes |
| File with no entry of its own in such a folder | saved | no |
| File with `deny write,delete`, mode 444, `uchg`, or `uappnd` | refused, `NotWritable` | no |

So the save of a new file leaves one too, through `renamex_np` and not `replaceItemAt`. The staged file inherits the
entry when it is made. Any failure after that in such a folder, a cancelled export among them, would likely leave it.
That last step was inferred and not run.

### Reach

- `~/Desktop`, `~/Documents`, `~/Downloads`, and `~/Public` carry `group:everyone deny delete` with no inheritance
  flag, so their files do not get it.
- `/Users/Shared`, `/Applications`, `/Library`, and `/Users` carry no access list.
- A web search returned titles of user forum threads about keeping users from deleting files in a shared folder. The
  threads tried could not be fetched, so they show nothing about a person who saves into one.
- A file server that lets a user create and not delete was not tried. The refusal would then be the server's, and
  clearing the staged file's access list on the Mac may not help.

What would settle it is a person's own report, or the user's word, of saving into a folder or share that does not allow
delete.

### The planned change to `rename(2)`

It does not remove this bug. "Decided 2026-12-31" in
[A save can leave the path empty for a moment](20261228-a-save-can-leave-the-path-empty-for-a-moment.md) copies the old
file's metadata to the staged file, the access list with it. On the host, after `copyfile` with `COPYFILE_METADATA`,
the rename failed with errno 13 and so did the removal of the staged file. Without the copy, the rename failed and the
removal worked. The "Critique 2026-12-31" there changes which extended attributes are copied, not the access list.

A new file already goes through a rename, so that case does not change either.

## Out of date since 2026-12-31

"Cause" names a `replaceItemAt` call and line numbers that are gone. Since "Replace a saved file with one rename over
it", a save renames the staged file over the old one. The fault is reported as unchanged, by the agent that built
that change: the copied access list still denies removing the staged file. It was not rerun.
