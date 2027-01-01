# uniterm cannot finish quitting while a read is stuck on an SMB share

**Status:** proposed. [UTERM-091](../proposals/UTERM-091-read-and-write-files-in-helpers.md) carries it, with the open
question on holding an open file.
**Observed:** 2026-12-28
**Estimate:** large; [UTERM-091](../proposals/UTERM-091-read-and-write-files-in-helpers.md) settles where reads go
and has not built it yet. One design decision is open, found on 2026-12-30: whether uniterm still holds, checks, and
closes the open file once a helper reads it. See "Critique 2026-12-30". Its tests ran on 2026-12-31; see "Quit tests, 2026-12-31". Before that it waited on them, per "Decided 2026-12-31"
**Purpose:** the viewers show the user's files, per `README.md` line 6, and a drive that stops answering must not keep
uniterm from quitting and starting again, per `spec/adr/ADR-07-failure-isolation.md` P2, line 17, and the Summary of
UTERM-091, line 31
**Reach:** a user with a file from an SMB share in a text, map, data, or image viewer, whose server stops answering
during a read, such as when the Mac leaves that network, and who then quits. The viewers' reads go through
`DriveReads`. Traced through the code, and seen in the app on 2026-12-28 against a loopback SMB server

## Observed

With a viewer's read stuck on an SMB share whose server stopped answering, Cmd-Q closes the windows within 2 seconds.
The menu bar passes to Finder. The process does not end. `ps` shows it as exiting (`?E`), with one lookup helper in
the same state, and the Dock keeps its tile with the running dot. It stays until the server answers or the share is
disconnected. `kill -9` has no effect.

While the old process is there, uniterm cannot be started again. A click on the Dock tile does nothing, and `open`
fails with error -600.

One stuck read is enough. A stuck lookup helper with no stuck read does not hold uniterm: it quit, and only the helper
stayed until the server answered. On NFS, uniterm quit in under half a second with four reads stuck.

Nothing saved was lost. The layout was written during the quit, with every tab, and its locks were free.

## Ways Out

- macOS shows "Server connections interrupted". Its Disconnect All ended the old process while the server stayed
  silent. uniterm then started and restored its windows, and the tab of an unreachable file said it could not be
  checked.
- `sudo umount -f` on the share ended it too. So did `diskutil unmount force` in one run. In another run a plain
  `diskutil unmount` had already hung, and the forced one after it did not end the process.

## Repro

In a VM, mount an SMB share. Open a file from it while the server holds back its READ calls, or drops every packet.
Sample uniterm and see a `uniterm.drive-read` thread in `pread`. Press Cmd-Q. Watch the process with `ps`.

## Cause

macOS does not end a process while one of its threads is inside this SMB read. The reads run in uniterm.

## Fix

It needs a design call:

1. Read viewers' files in a helper process that uniterm can leave behind. uniterm then has no call of its own on the
   share. A stuck lookup helper did not hold uniterm, so a read helper is expected not to either. That is not tried.
   Every viewer's read changes. The user chose this on 2026-12-28, and
   [UTERM-091 "Read and Write Files in Helpers"](../proposals/UTERM-091-read-and-write-files-in-helpers.md) proposes it.
2. Keep the reads, and say at quit that uniterm will not end until the share answers or is disconnected. The user can
   then disconnect first. The restart stays blocked for a user who quits anyway.
3. Keep the behavior and write it down for users, with Disconnect All as the way out.

Closing the stuck descriptors at quit is no option as far as tried: the last `close` of a file blocks on a frozen SMB
share too.

## Triage 2026-12-29

The bug is still there. The reads still run inside uniterm: `DriveReads` in
`Packages/UnitermKit/Sources/SourceAccess/DriveReads.swift` runs each one on an in-process queue,
`uniterm.drive-read`. The 28 `DriveReadsTests` passed in the VM, one of which asserts that queue.

The quit, the failed restart, and the ways out were not run again. They rest on the VM run of 2026-12-28, with an
impacket SMB server on loopback. No code trace can show what macOS does with the process.

### Is it a bug?

Yes. P2 of `spec/adr/ADR-07-failure-isolation.md` says work that can stop answering runs where its failure can be
contained, in a separate process where nothing inside the app can bound it. A user who reads from an SMB share whose
server stops answering, and then quits, cannot start uniterm again until the server answers or the share is
disconnected. Every terminal is out of reach for that time.

The case that it is accepted: the server must stop during a read, macOS offers Disconnect All, nothing saved was lost,
and the system holds the process, not uniterm. UTERM-089 also records the reads in uniterm as an ADR-07 deviation. That
does not make it intended. The entry names UTERM-091 as what moves the reads out, and the carve-out C1 is for work that
cannot be moved.

### What UTERM-091 covers

UTERM-091 covers this bug. Its Motivation describes it. M2, M3, and M4 each require that uniterm quits and starts again
on a frozen SMB drive while their kind of read is stuck, and M6 repeats that for each kind of work. The bug is fixed
for every viewer only once M2 to M4 are built.

One case its checks do not name: uniterm holding an open file of the share with no read stuck, such as a file that waits
for its turn to read. The last `close` of a file blocks on a frozen SMB share, and a process that ends closes its
files. Whether that holds the quit was not tried. The proposal does not say that uniterm ends up holding no open file of
a user's drive.

## Triage 2026-12-30

The cause is not fixed. By a trace, the text, map, table, and image readers still call `DriveReads`, which runs each
body on an in-process queue (`DriveReads.swift`, lines 546-558). No reading helper exists, and every UTERM-091 milestone
reads NOT STARTED. None is in `spec/proposals/queue.md`. No build or test was run this time.

The two related bugs, on a driver's start and on reading a driver package, fix nothing here. A fix for the second ahead
of UTERM-091 would not let uniterm quit either.

The first of the three choices under "Fix" is settled:

- UTERM-091 "File reading moves into helpers", lines 64-72, and its Decision Log, line 320, both credited to the user on
  2026-12-28. It rejects the other two choices.
- It replaces, for where reads run, UTERM-089 "Viewers' lookups move too, and their reads get a limit for each drive",
  lines 350-362, credited to the user on 2026-12-25, which keeps reads in the viewers. UTERM-089 lines 122-125 record
  the quit as a deviation under that decision. So the present behavior is not by design.

`DriveReadsTests.swift` line 554 asserts the in-process queue's label. No test found asserts that a stuck read may hold
the quit.

What is left is large: the work is UTERM-091 M1 for the helper, and M2 to M4 to move each viewer's reads. Nothing is
left to decide about the fix itself. Scheduling those milestones is the open step.

## Critique 2026-12-30

A second reading upheld the report, by reading the code and the proposals. Nothing was run. The failed quit rests on
one run against a loopback SMB server, and no real file server was tried.

"Nothing is left to decide about the fix itself", in the triage above, is too strong. One design call is open.

UTERM-091 does not say whether uniterm still receives, checks, and closes the open file once a helper reads it.
`spec/proposals/UTERM-089-folder-and-file-lookups-run-in-a-helper-uniterm-can-end.md`, lines 311-318, a decision
credited to the user, has the helper pass the open file to uniterm, and says "A later read or close there still can"
block. UTERM-091, lines 17-19, amends only the parts that leave reads in uniterm. uniterm's own `fstat` and `close` of
such a file run in the app, in `LookupFileChecks` and `LookupFileCloser` of `LookupWire/LookupFile.swift`. UTERM-089,
lines 1221-1222, records both calls blocked on a frozen SMB share. So moving the reads alone may still leave uniterm
unable to quit. Whether either call holds a quit has not been tried.

The critic recommends that uniterm hold no descriptor of a file on another volume. That narrows a decision recorded as
the user's, so it is the user's call. Two runs come first: a quit with only a `close` stuck, and a quit with only an
`fstat` stuck.

This bug is the same defect that UTERM-091 describes in its Motivation, at lines 35-44, and its M2, M3, and M4 each
require the quit and the restart, at lines 278, 286, and 294. The file stays open until those land. UTERM-091's
References do not link it.

Two cases its milestones do not check:

- A quit with a stuck `fstat` or `close` and no read stuck. The triage of 2026-12-29 raised the `close` only, and the
  one above dropped it.
- An image with no room for a local copy. Today the decoder gets the drive's own file, at lines 51-52 of
  `ImageViewerApplet+Reading.swift`, so uniterm holds it too. UTERM-091, lines 113-114, sends the bytes to memory
  instead, and M4 has no check for it.

## Decided 2026-12-31

The user answered on 2026-12-31: two tests run first. A quit with only a `close` stuck, and a quit with only a file
check stuck, show whether either keeps uniterm from quitting. Whether uniterm still holds the open file waits on that
result. Until then the user's decision of 2026-12-25 stands, that the helper passes the open file to uniterm.

The tests ran later that day. See "Quit tests, 2026-12-31".

## Triage 2026-12-31

The cause is still there. `DriveReads` runs each read on an in-process queue, `uniterm.drive-read`, and no reading helper
exists. UTERM-091 is accepted, every milestone reads NOT STARTED, and none is in `spec/proposals/queue.md`. The 28
`DriveReadsTests` passed in the VM, one of which asserts that queue.

The stuck quit was not run again, so it still rests on the run of 2026-12-28. The two tests of "Decided 2026-12-31" were
not run.

## Critique 2026-12-31

A second reading of the code and the specs upheld the report. It ran nothing. This is the defect that UTERM-091
already plans: its Motivation describes it, and M2, M3, and M4 each require the quit and the restart. What this file
adds to the proposal is the open question about `fstat` and `close` with the two tests that come first, an image with
no room for a local copy, which M4 has no check for, and the ways out.

On the open question, two records credited to the user pull apart. The 2026-12-25 decision in UTERM-089, lines
311-318, has the helper pass the open file to uniterm. UTERM-091, "Every file call of uniterm's own moves", lines
163-166 and 197, dated 2026-12-28, moves any call uniterm's own code makes on a file the user chose, which read
literally covers `fstat` and `close`. The 2026-12-31 answer above is the latest: the earlier decision stands until
the two tests run.

- A third case for the same VM session. Nothing is stuck, but uniterm still holds an open file of the frozen share
  when it quits, such as a file waiting behind the drive's four places. The kernel then closes it as the process ends,
  and the last `close` blocks on a frozen SMB share, per UTERM-089, lines 1221-1222. If that holds the quit, moving
  the `fstat` and `close` calls is not enough, and uniterm must hold no such file at all. uniterm must be the file's
  only holder in these runs.
- If uniterm stops holding the file, the reading helper must still get the same file that was checked. Opening it
  again by path brings back the swap the 2026-12-25 decision closed. UTERM-091 names no mechanism for that.
- UTERM-091's "Design Decisions (Open)" says "None", and its References do not link this bug. Someone who builds from
  the proposal would not learn that part of its design waits on these tests.
- M2 to M4 clear the viewers only. A controller's PDF input also goes through `DriveReads`, at
  `ScriptHost/ScriptInputs.swift`, line 40, and only M6 covers it. Saves are M5.
- More files the fix would touch: `TableData/TableLoader.swift`, `ScriptHost/ScriptInputs.swift`,
  `SourceAccess/LocalCopy.swift`, `TextViewerApplet/DocumentHelperJob.swift`, and probably
  `LookupWire/LookupChannel.swift`. `DriveReadsTests.testABodyRunsOnAThreadOfItsDrivesOwn` asserts the in-process
  queue, and changes with the fix or stays for reads on the startup disk.
- "Critique 2026-12-30" cites UTERM-091, lines 113-114, for sending bytes to memory. That text is at lines 104-105.
- UTERM-095's draft cites this bug for whether a stuck launcher holds a quit. One VM session could cover both.

## Decided 2026-12-31, on the tests

The user answered on 2026-12-31: the three quit tests run now, in the test VM, against an SMB server set up inside it
and removed after. Their results are recorded here. The open question goes into UTERM-091, and this bug is marked as
carried by that proposal.

## Quit tests, 2026-12-31

The three tests ran in the VM `uniterm-ui2`, on macOS 26.6.2, against two SMB servers inside it, both on loopback.
The server, the share, and the test user were removed after. Each test ran once on each server.

### How they ran

They ran in a changed form. uniterm's own code did not make the calls. A probe library, loaded into the uniterm
process with `DYLD_INSERT_LIBRARIES`, opened one 16 MB file of the share and read its first 16 bytes. On a command it
then called `fstat` or `close` on that descriptor, on a thread of its own. So the process was uniterm, with its
windows, its helpers, and its usual quit, and the open file and the stuck call were the probe's. uniterm opened no
file of the share itself, so its `LookupFileChecks` and `LookupFileCloser` queues were not in the runs. `lsof` named
uniterm as the file's only holder before each freeze.

- The app was the debug build that the VM's last UI run left, built 2026-12-31 18:10 UTC, started from its binary with
  the settings, layout, and browser folders that a UI test sets, each in a scratch folder.
- The first server was Apple's `smbd`, with a share of a new local user's folder, mounted with `mount_smbfs`. The
  mount negotiated SMB 3.0.2, with file leases. Limited to the SMB 2 family in `nsmb.conf`, it took SMB 2.1, still
  with leases. No setting that turns leases off was found.
- The second server was impacket 0.13.1, on port 1445, as in the runs of 2026-12-28. Its mount negotiated SMB 2.002,
  which has no leases.
- The file sat open for 45 seconds. Then a `pfctl` rule dropped every loopback packet of the server's port. The
  `fstat` or `close` came 3 seconds later, and the quit 12 to 18 seconds after that.
- The quit was `osascript -e 'tell application id "dev.uniterm.app" to quit'`, not a key press. With no file open and
  the share frozen, it ended uniterm in 0.44 seconds.
- `ps` was read every 0.2 seconds for 150 seconds after the quit. A process still there was then sampled, sent
  `kill -9`, and watched until the server answered again, about 196 to 218 seconds after the quit.
- A control ran on each server: the same steps with a `pread` of 4096 bytes stuck, which is this bug.

### Results

| Test | Apple's `smbd`, SMB 3.0.2 with leases | impacket, SMB 2.002 without leases |
| ---- | ---- | ---- |
| Only a `close` stuck | Could not be made. The `close` returned 0 at once on the frozen share. uniterm then quit in 0.34 s | The `close` blocked. uniterm did not end in 150 s. It ended 8.4 s after the server answered |
| Only a file check stuck | The `fstat` blocked. uniterm did not end in 150 s. It ended 0.6 s after the server answered | The `fstat` blocked. uniterm did not end in 150 s. It ended 8.1 s after the server answered |
| Nothing stuck, one open file held | uniterm quit in 0.45 s | uniterm did not end in 150 s. It ended 20.3 s after the server answered |
| Control: a `pread` stuck | uniterm did not end in 150 s. It ended 0.8 s after the server answered | uniterm did not end in 150 s. It ended 8.5 s after the server answered |

- In every run that did not end, `ps` showed the process as exiting, `?E`, within 0.5 seconds of the quit, and
  `kill -9` changed nothing. These match "Observed" above.
- A sample before the quit shows the stuck thread in each such run, such as `do_close` in `close` of
  `libsystem_kernel.dylib`, and `do_fstat` in `fstat`. In the held runs it shows no probe thread in a file call.
- No stack of the exiting process was had. `sample` said it "cannot examine process" with and without `sudo`, and
  `spindump` reported no samples for it.
- On impacket the stuck `fstat` run and the stuck `close` run also held the open file, which alone holds the quit
  there. On Apple's server the held file alone did not hold the quit, so that `fstat` run shows the `fstat` by itself.
- A `sample` of uniterm taken while a `pread` was stuck stayed as an exiting process itself until the server
  answered. It had already written its file.
- The first `pread` control on Apple's server read a part of the file that was in the cache. It returned at once, and
  uniterm quit in 0.36 s with the file still open. The table's control read a part not read before.

The scripts, logs, and samples are in the session's scratch folder and not in the repo.

### What the results say about the open question

This is evidence for the question in UTERM-091, "Whether uniterm keeps holding an open file of a frozen SMB share".
It does not answer it.

- A stuck `fstat` of a file on the share kept uniterm from quitting on both servers, as a stuck read does.
- A stuck `close` kept uniterm from quitting on the server where a `close` could be made to block.
- An open file with nothing stuck kept uniterm from quitting on impacket and not on Apple's server. So whether a held
  file holds the quit depended on the server or the SMB version.
- On Apple's server the `close` and the quit did not wait for the server. File leases are a likely reason, since that
  mount had them and impacket's did not. That was not tested: no run had Apple's server without leases, or a lease
  that another client's open had taken away.
- The process that makes the call is what stays. That is the same as for a read, and the runs give no sign that
  `fstat` and `close` differ from `pread` in it.

### Not covered

- uniterm's own `LookupFileChecks` and `LookupFileCloser` paths, and a file that waits behind a drive's four places.
  The states were made by the probe.
- A real file server or NAS, a mount made by Finder's Connect to Server, a server on another machine, and the host's
  newer macOS.
- A freeze that holds back only some calls, and a server whose process is stopped while its connection stays up.
- A second run of each test. Each ran once on each server.
- Starting uniterm again while the old process stayed, and the ways out. "Observed" and "Ways Out" above still rest
  on 2026-12-28.
