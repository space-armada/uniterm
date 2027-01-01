# A save on an SMB share can leave the file unopenable for a moment

**Status:** open
**Observed:** 2026-12-31, in a test VM on macOS 26.6.2, while checking drives for
[a save can leave the path empty for a moment](20261228-a-save-can-leave-the-path-empty-for-a-moment.md)
**Validation:** measured with a temporary package test in a scratch clone, with the server and the mount on the same
machine. The cause was not traced, and no remedy was tried. An SMB server that is not macOS was not checked.
**Purpose:** a save of a file a person chose is atomic, so the file is whole, old or new, per the doc comment in
`Packages/UnitermKit/Sources/AtomicFile/FileReplacement.swift` and
`spec/proposals/UTERM-091-read-and-write-files-in-helpers.md`, lines 133-137 (decided by the user, 2026-12-28)
**Reach:** a person who saves over an existing file on an SMB share while another program opens that file, such as a
program that reloads the file when it changes. No real program was seen to hit it.

## Observed

While one thread saved over a file on the share, `open` on its path sometimes found nothing there. `lstat` never did.

| Replace with | Saves | `open` found nothing |
|---|---|---|
| `replaceItemAt` | 156 | 19 |
| `replaceItemAt` | 159 | 36 |
| `rename(2)` | 153 | 29 |
| `rename(2)` | 138 | 17 |

With no saves, `open` never failed.

## Expected

The path opens at every moment of a save, on the old file or the new one.

## Cause

Not traced. The gap shows with both calls, so replacing with one `rename(2)` neither closes it nor widens it.

## Repro

1. In a test VM, share a folder over SMB and mount the share on the same machine.
2. Save over one file on the mount many times through `FileReplacement`.
3. On other threads, `open` the path in a loop and count the failures.

Expected: no open fails.

Actual: by the counts above, a share of the opens that fall during saves find nothing.

## Fix

Not known. Tracing the cause on the share comes first.
