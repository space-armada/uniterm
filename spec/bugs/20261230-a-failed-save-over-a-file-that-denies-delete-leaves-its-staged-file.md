# A failed save over a file whose access list denies delete leaves its staged file behind

**Status:** open
**Observed:** 2026-12-30, on the host under macOS 27.0, by a scratch program that compiled the `AtomicFile` sources and
saved through `FileReplacement.writeSynchronously`
**Validation:** seen once on the host, with one save. Not run in the app, in a package test, or on macOS 26.6.2
**Purpose:** a save that fails leaves nothing behind and the old file whole, per the doc comment in
`Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift`, lines 202-203: "A failure removes the temporary file
and leaves the old file as it was."
**Reach:** unproven; find an ordinary way a file comes to hold an access list entry that denies delete, such as an
inherited entry from a shared folder or a file server, and save over such a file from the app. The person needs to be
allowed to write the file and its folder otherwise

## Observed

The target had the access list entry `everyone deny delete`. The save failed with Cocoa error 513, and the old file was
unchanged. A hidden file named `.uniterm-<UUID>` stayed beside it. It carried the same access list, and `rm` on it
answered "Permission denied" until `chmod -N` removed the list.

Each failed save would likely leave another such file. Only one save was run.

## Cause

`replaceItemAt`, at line 258 of `FileReplacement.swift`, copies the old file's access list onto the staged file before
it swaps the two, and then fails. The `catch` at line 266 removes the staged file with `try? manager.removeItem`. The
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
