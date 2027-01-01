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

## Investigation, 2026-12-31

Still a bug with the save as it is now, one `rename(2)` of the staged file over the old one. A plain `rename(2)` with
none of uniterm's code shows the same thing, so the cause is below uniterm.

All of it ran in a test VM on macOS 26.6.2 (25G83), whose SMB client is `smbfs` 6.0.1, with the server and the mount on
the same machine. The save code was a scratch copy of `AtomicFile` at "File the inspector copy that ends silently for an
unencodable value", built as a command-line probe. One process saved 65,536 bytes over one file in a loop. Other
processes opened the file, read it to the end, and closed it, in a loop. Each read was checked to hold one whole
version. This differs from the first measurement, which looked from threads of the saving process.

### What was measured

Against macOS's own server, SMB 3.0.2:

| Replace with | Readers | Saves | Opens that failed |
|---|---|---|---|
| no saves | 1 | 0 | 0 of 594,423 |
| uniterm's save, four runs | 1 | 1,131 | 0 |
| uniterm's save through its public call | 1 | 325 | 0 |
| `replaceItemAt` | 1 | 311 | 0 |
| `rename(2)`, with and without a flush | 1 | 638 | 0 |
| `rename(2)`, reader holds the file open 2 ms | 1 | 341 | 0 |
| uniterm's save | 4 | 308 | 6 |
| `rename(2)` | 4 | 358 | 8, in 5 saves |
| uniterm's save | 8 | 263 | 13 |
| `rename(2)` | 8 | 267 | 4 |

- Every failure was `open` answering `ENOENT`. No read was ever short, empty, or mixed.
- Every failure was one open. The next open by the same reader worked. The failed open took 0.8 to 4.7 ms, and 47.6 ms
  once, where an open that works takes about 0.03 ms. All 31 overlapped the save's rename call.
- `lstat` and `stat` never failed: 0 of 22.5 million and 0 of 24.1 million looks, beside 260 and 286 saves.
- With one reader no open failed in 2,746 saves. That is "not seen", not "cannot happen".

Against a server that is not macOS, impacket 0.13.1's `smbserver.py`, SMB 2.002:

| Replace with | Readers | Saves | Result |
|---|---|---|---|
| uniterm's save | 1 | 159 | no failure |
| `rename(2)` | 1 | 265 | no failure |
| `rename(2)` | 4, one look every 3 ms | 423 | no `ENOENT`; 1 read held bytes of two versions |
| uniterm's save | 4, one look every 3 ms | 298 | no `ENOENT`; 1 read held bytes of two versions |

This server answers one request at a time. Four readers that looked without a pause left it 2 saves in 20 seconds, so
that run measured nothing. A look took about 43 ms here, so far fewer opens fell inside a rename than on macOS's
server. The two mixed reads were not traced.

### Cause

The macOS SMB client does not send a replacing rename. A packet capture of the mount shows what one `rename(2)` over an
existing file becomes on the wire. Every rename request carried `ReplaceIfExists` 0, on both servers.

When some process on the Mac has the old file open, it is three requests:

1. Rename the old file to `.smbdeleteAAA` and a number.
2. Rename the staged file to the name.
3. Open `.smbdeleteAAA...` and mark it for deletion.

When nothing on the Mac has the old file open, it is two:

1. Open the old file and mark it for deletion.
2. Rename the staged file to the name.

Between the first request and the rename of the staged file, the server has no file at the name. That lasted a median
of 0.26 ms with readers and 1.0 ms without, and up to 49 ms.

The failed opens come from the first form. All 17 in the two captured runs were the same request: the reader's open
reached the server as an open of `.smbdeleteAAA...`, and the server answered that the name was not found. The reader
had looked the name up while it still led to the old file. The client then renamed that file aside and deleted it. The
reader's open went to the server after that, under the file's new name. On a local drive the same open succeeds, because
the old file lives on without a name. Over SMB the open needs a name that the server still has.

So it is the client's rename that is not atomic. It is not the metadata copy, the staged file, a refusal by the server,
or the client's name cache. `lstat` never fails because the client answers it from what it already holds.

### What the wire order also means

Nothing here was forced to fail, so this part is read from the captures and the code, and was not reproduced.

- Another computer that opens the file on the same server can be told it does not exist, for the 0.2 to 1 ms above.
- With no opener, the old file is deleted before the new one is renamed in. If that rename then fails, the old file is
  already gone. Another client creating the name in the gap would do it, since the rename does not replace.
  `FileReplacement.writeSynchronously` then removes the staged file in its `catch`, so the old bytes and the new ones
  are both lost. The doc comment's "leaves the old file as it was" does not hold for that case on a share.

### Remedies tried

| Call | On the share | Keeps |
|---|---|---|
| `renamex_np` with `RENAME_SWAP` | refused, errno 45, 189 of 189 | not usable |
| `exchangedata` | refused, errno 45, 190 of 190 | not usable |
| `replaceItemAt` | works; the first measurement saw the same failures | nothing more than `rename(2)` |
| Writing over the old bytes in place | no failed open in 118 and 124 saves, one reader | not a whole file at every moment |
| Opening with `O_TRUNC`, then writing | 2 empty reads in 132 saves | not a whole file at every moment |

No call was found that makes the client send a replacing rename.

### What stays unknown

- Samba, Windows, and NAS servers. The client's requests were the same against both servers tried, and the client
  chooses them, so the same is likely there. It was not measured.
- Whether a program that reloads a file on change hits it. Every failure needed two or more readers looking without
  a pause.
- The two mixed reads on the impacket server.
- Whether a failed second step loses the old file in practice. It follows from the order of the requests.
- macOS 27. The VM runs 26.6.2.
- `fs_usage` was not run. The reader's own error number and the capture stood in for it.

### Options

1. **Keep the one rename, and say what a share gives.** The doc comment already limits "a whole file at every moment"
   to a local drive. It would also say that on an SMB share macOS replaces the file in two or three steps. Keeps every
   guarantee the save has on a local drive, the link owner check, and the carried metadata. Leaves the failed open and
   the gap for other computers, which only Apple's client can close.
2. **Also keep the staged file when the rename fails and the old file is gone.** Today that failure removes the staged
   file. The save would instead try to move the staged file to the free name, and on a second failure leave it and name
   it in the error. Keeps everything option 1 keeps, and restores "a failed save never loses both versions" on a share.
   Does not close the failed open. It can be tested through the `renamingOver` seam, with a rename that removes the
   target and fails.
3. **Write in place on an SMB share, with a kept copy of the old bytes.** No open is refused. A reader can see a file
   partly written, and a crash or a dropped connection leaves a torn file whose recovery depends on the kept copy. Gives
   up "the old version or the new one", which is the guarantee this bug is about. Keeps the metadata, since the file is
   never replaced.
4. **Hold the old file open across the rename.** The client then renames the old file aside instead of deleting it
   first, so a failed second step leaves the old bytes under a `.smbdeleteAAA` name. Not tried. It rests on behavior
   Apple does not document, leaves the failed open, and is the form in which the failed opens were seen.
5. **Report it to Apple.** The replacing rename exists in SMB 2 and the client does not use it. Filing publishes the
   report, so it is the user's to decide.

The probes, logs, captures, and VM state listings are in the session's scratch folder and are not kept in the repo.

## Note, 2026-12-31: a failed save no longer loses both versions

The failed-save gap under "What the wire order also means" is closed in `FileReplacement`. A failed rename now removes
the staged file only when the old file is seen at the name, unchanged, and still opens. Otherwise the staged file takes
the name if it is free, and the save succeeds. When it cannot, the staged file stays and the error names it. This was
tested through the rename seams on a local drive. No share was used.

The moment a reader is refused stays. It comes from the SMB client, and the status stays open for it.

