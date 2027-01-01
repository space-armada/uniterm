# UTERM-095: Start Each Driver Through a Launcher

**Status:** draft
**Created:** 2026-12-31
**Updated:** 2026-12-31

## Dependencies

- None. The fix for
  [reading a driver package on a dead drive](../bugs/20261227-reading-a-driver-package-on-a-dead-drive-holds-a-shared-thread.md)
  is earlier in the same Run and is separate work. See "What this proposal leaves alone".

## Impacts

- UTERM-004 — "Exec launch context" names the arguments, the folder, and the environment a driver starts with, and no
  resource limit. "A driver gets a fixed open-file limit" below adds one. UTERM-004 is implemented, so its text stays.
- UTERM-089 — its "ADR Deviations" entry on ADR-08 P1 for a driver's start, and the As built note that names the same
  gap, describe what this proposal removes. Its As built text that a process "is otherwise started with 256" is wrong
  for a helper in the app. See "Helpers keep the raised limit".
- UTERM-090 — its risk "More watches use up the open file limit" says the lookup helpers "raise their own limit". By
  the bug file's trace they already hold the raised one when they start.
- UTERM-091 — "Every file call of uniterm's own moves" lists "A driver's start, which changes folder inside uniterm"
  among the calls that stay, and M6 records the calls of a driver's start that can still hold uniterm. With a launcher
  the change of folder leaves uniterm, so both lines change.

## ADR Deviations

Each entry below depends on an open question. None is settled.

- ADR-10 P2 under C1: the launcher is a bundled executable that changes into a folder the user chose and runs the
  user's program. It needs the user's file access to do that, and the driver it becomes keeps that access as it does
  today. What bounds it instead is that it reads no data from outside: it takes its folder, its program, and its limit
  from uniterm.
- ADR-05 P4 and ADR-07 P2, no carve-out: a launcher stuck on a drive may stay after its pane closes or uniterm quits,
  if "Whether a stuck launcher may outlast a close or a quit" allows it. UTERM-091 lists the same deviation for its
  helpers on SMB.
- ADR-14 P11: a launcher that runs the program after the grant ended would act on an approval that is gone. "Whether
  the approval is checked again after the wait" decides whether that can happen.

## Summary

A small executable in uniterm's bundle starts each exec driver. uniterm spawns the launcher, which is on the startup
disk. The launcher changes into the driver's folder and runs the driver's program. A drive that stops answering then
holds the launcher, and no thread of uniterm's. The launcher also sets the driver's open-file limit to a fixed, stated
number before it runs the program.

## Motivation

### The freeze

The bug is
[a drive that stops answering just before a driver starts freezes uniterm](../bugs/20261226-a-drive-that-stops-answering-just-before-a-driver-starts-freezes-uniterm.md).

`ExecDriverChannel.start` spawns the driver on the main thread, through `ExecTransport.spawn`
(`ExecDriverChannel.swift:319-322`). The spawn adds a change of folder (`ExecTransport.swift:170`) and calls
`posix_spawn` with the program's path (`ExecTransport.swift:181`). `posix_spawn` changes folder and runs the program
before it returns. `begin` calls `channel.start()` at `MainWindowController+Exec.swift:698`. The folder lookup just
before it, at line 465 of the same file, goes through a lookup helper. Its own comment says that the start changes
into the folder on the main thread.

ADR-08 P1 says the main thread never waits on work whose duration uniterm does not bound. No decision accepts this
wait. UTERM-089 lists it under "ADR Deviations" as a run's best guess that the user has not ruled on, and UTERM-091
leaves a driver's start where it is and says "It has a bug file of its own".

Run on 2026-12-29 in the test VM, by the bug file, with a temporary package test that was removed afterwards. It served
an NFS share over loopback, mounted hard, and dropped its packets for 15 seconds as each start went on. The test held
and answered the start's folder lookup itself, so the real helper was not used.

| Case                                                    | Longest main thread gap |
|---------------------------------------------------------|-------------------------|
| Folder on the share, opened just before, default cache  | 0.1 s, in 3 runs        |
| Folder on the share, mounted with `noac`                | 16.0 s                  |
| Program on the share, local folder, default cache       | 16.0 s                  |
| Program on the share, local folder, mounted with `noac` | 16.0 s                  |

SMB, macOS 27, a real server, and the app's own window were not tried. The repro was not run again in the triage or
the critique of 2026-12-30, and not for this proposal. Both read the code.

Who meets it: a user who chooses Run or Restart on a pane whose driver has its program or its folder on a network
drive that stops answering. For a bare executable nothing looks at the program before the start, so the drive may have
stopped long before. A package's interpreter gets a `stat` and an `access` off the main thread first
(`MainWindowController+ExecPackage.swift:123-139`), and a native entry runs from a verified copy, by the critique. For
an interpreter only the window after that check is left.

### The inherited limit

The bug is
[drivers and helpers inherit the open file limit that libghostty raises](../bugs/20261228-drivers-and-helpers-inherit-the-file-limit-libghostty-raises.md).

`UnitermMain.main` starts libghostty before anything else (`App/Main.swift:11`). By the bug file's trace of the pinned
Ghostty commit, libghostty raises the process's soft limit on open files at start and restores the old one for a
terminal's own child. Ghostty's source is not in the checkout, so the critique did not read it again, and neither did
this proposal. By the same bug file, the raise itself was measured in a package test on 2026-12-29.
`ExecTransport.spawn` sets no limit, so a driver inherits the raised one. The running app's limit, and a real driver's, were not measured.

No program is known to be harmed. `CLAUDE.md` "Applet Attributes" asks that implicit inheritance be raised with the
user as an explicit decision. UTERM-004 "Exec launch context" asks how a driver starts "without hidden inheritance from
uniterm", and its rationale turns down a design where "identical declarations behave differently depending on how
uniterm launched".

`posix_spawn` has no attribute for a resource limit, by the bug file. Lowering uniterm's own limit around a spawn is
unsafe, since other threads open files meanwhile. A launcher sets the limit in its own process, and the program it
runs keeps it.

### What a launcher changes

Today a start either succeeds or throws inside `begin`, in one step on the main thread. `begin` sets the run's owner,
its grant, and the `.running` state before `channel.start()`, and a throw undoes them
(`MainWindowController+Exec.swift:695-707`). With a launcher, `posix_spawn` succeeds once the launcher runs. A missing
program, a folder that is gone, and a drive that never answers all show up later, or never. Every open question below
follows from that.

## Design Decisions (Settled)

### A launcher starts each driver

A small launcher in uniterm's bundle changes into the driver's folder and runs the driver's program. No thread of
uniterm's can then get stuck on the drive.

**Decided by:** user, 2026-12-31

### A driver gets a fixed open-file limit

A driver gets a fixed, stated open-file limit. It is the same however uniterm was launched. The launcher sets it.

The number is open. See "Which number the limit is".

**Decided by:** user, 2026-12-31

### Helpers keep the raised limit

Helpers keep the limit that libghostty raises, and the code says so.

The doc comment in `LookupFileLimit.swift`, lines 3-7, says a process "starts with a soft limit of 256" and "Only the
helper's limit is raised". Both are false in the app, by the bug file's trace. "No process inherits it" holds, since
the lookup helper's profile denies fork and exec (`LookupSandbox.swift:23-24`).

**Decided by:** user, 2026-12-31

### What this proposal leaves alone

- The exec wire. A driver's messages do not change, and its version stays 0.
- Reading a driver's package, and the check of its interpreter. The user decided on 2026-12-31 to fix
  [that bug](../bugs/20261227-reading-a-driver-package-on-a-dead-drive-holds-a-shared-thread.md) ahead of UTERM-091,
  with turns for each drive. This proposal does not redesign it.
- Whether uniterm still holds a file a helper opened. The user decided on 2026-12-31 that two tests run first, in
  [uniterm cannot finish quitting while a read is stuck on SMB](../bugs/20261228-uniterm-cannot-finish-quitting-while-a-read-is-stuck-on-smb.md).
- Automatic retries. A start that fails or is given up on is tried again only by the user's Run or Restart, so
  `CLAUDE.md` "Retries" asks for no limit or backoff here. The interface guidelines already say that a check uniterm
  makes by itself never starts a program.

**Decided by:** new-proposal, 2026-12-31

## Design Decisions (Open)

### 1. What the pane shows and offers while a start waits

A start can now sit unfinished for as long as a drive stays silent. Today the strip passes from "is being verified" to
running in one step.

1. After a short wait, the pane says that the drive is not answering, and offers a way to give up that ends the
   launcher. Recommended by the triage of 2026-12-30. The interface guidelines give half a second for such words in a
   viewer, and name the drive where uniterm knows it.
2. The pane shows a starting state with no words about a drive and no way to give up. Closing the pane is then the only
   way out.
3. A start that has not answered within a fixed time ends by itself with the reason, and Run tries again. ADR-08's
   "Alternatives Considered" names the cost of a timeout: it trades false failures against long waits. Here the wait is
   off the main thread, so only the false failure is left.

Not settled by either bug file: the words, whether Restart is offered beside giving up, and what a program that asked
for the start is told.

### 2. Whether the approval is checked again after the wait

`start` asks the grant, the controller's cover, and the folder again after its last lookup, and nothing suspends
between those checks and `begin` (`MainWindowController+Exec.swift:460-507`). A slow launcher adds a wait after them.
The grant could end, or the folder could be replaced, before the launcher runs the program. ADR-14 P11 says queued work
cannot keep authority after its grant is revoked.

1. No second check. The checks stay where they are, before the spawn. A program can then run after its approval ended,
   for as long as the drive was silent.
2. Ending the approval ends the pending start. A revoke, a close, or a controller that lets go of the pane ends the
   launcher before it runs the program. This leaves a race: the launcher may already be inside the call that runs the
   program.
3. Two steps. The launcher changes folder and reports that it has. uniterm then checks the approval and the folder
   again, with nothing suspending, and only then tells the launcher to run the program. A program on a silent drive
   still waits after that second check, inside the launcher.

The bug files give no recommendation. Under every option, what ends a pending start has to be named: the user giving
up, a revoke, a pane that closes, and a quit.

Whether the launcher can tell that the folder it entered is the one that was approved is part of this. Today the spawn
changes folder by path, after the comparison with the approved real path at line 488.

### 3. When the run becomes live

`begin` gives the run its owner and its grant, tells the applet, and sets `.running` before the driver exists. The doc
comment on `start` gives a reason for the order: the applet learns of the driver before the driver can reach it, so its
clipboard policy tightens first.

1. Live at the spawn of the launcher, as today. A late failure then undoes the owner, the grant, the applet's notice,
   and the pane's control mark.
2. A state of its own between verifying and running. The run is live once the launcher reports that the program is
   running. Until then no owner or grant exists to undo.
3. Live at the spawn for the applet's policy only, so it still tightens first, and for nothing else until the program
   runs.

The bug files give no recommendation. Options 2 and 3 need the launcher to report a start that worked, which question 4
decides.

### 4. How the launcher reports a start that failed

A missing program, or one that is not executable, no longer throws at `ExecTransport.swift:181`. Both bug files leave
this call open, and it is decided once for both.

1. A pipe that closes when the program runs. The launcher writes the failed step and its error number to it. An end of
   the pipe with nothing written means the program is running. uniterm can then tell a failed start from a driver that
   ran and exited, and can say which step failed.
2. A reserved exit status, with the reason on stderr. A driver that exits with the same status reads as a failed start.
3. No report of its own. The launcher exits, and the pane says the driver ended, with whatever stderr holds.

The bug files give no recommendation. The triage asks that the launcher keep the driver's process group and its
registration with the child guard. When the launcher replaces itself with the program, the process ID stays, so the
group does too. The registration names the process by ID and start time (`ExecTransport.swift:196-199`). Whether the
start time survives that step was not checked.

The message and its undo also depend on question 3.

### 5. Whether a stuck launcher may outlast a close or a quit

At quit, uniterm sends every driver SIGTERM, waits at most `driverQuitGrace` of 0.5 seconds in all, and sends SIGKILL
(`WindowSet.swift:627-656`). A launcher stuck in the kernel on a silent drive may not end on either signal.

What is known, from
[the SMB quit bug](../bugs/20261228-uniterm-cannot-finish-quitting-while-a-read-is-stuck-on-smb.md), seen in a VM
against a loopback SMB server on 2026-12-28: `kill -9` had no effect on a process with a read stuck on SMB. A stuck
lookup helper did not hold uniterm, which quit and left the helper until the server answered. On NFS, uniterm quit in
under half a second with four reads stuck. The critique reads this as favoring a launcher.

Not checked, by the bug file: whether SIGKILL ends a stuck launcher, and whether a stuck launcher holds a quit. A
change of folder and a start of a program are other calls than a read.

1. It may. uniterm signals it and goes on, and the launcher stays until the drive answers or is disconnected. This
   departs from ADR-05 P4, as UTERM-091's helpers do. A limit on how many may remain for each drive, as lookup helpers
   have, would bound it.
2. It may outlast a close, and a quit says that a start is still stuck and names the drive.
3. A new start on a drive is refused while a launcher is stuck there. This limits what can be left to one for each
   drive, and ends a second Run with the reason.

The bug files give no recommendation. M1 runs the two checks first, since their result can remove an option.

### 6. Which number the limit is

The user decided that the limit is fixed and stated. The number is open.

1. 256. `LookupFileLimit.swift` and UTERM-089 give it as the soft limit a process otherwise starts with. A driver would
   then get what a program in a terminal gets when uniterm was started the usual way. That number was not measured for
   this proposal.
2. 10240. It is what the lookup helper raises itself to, by UTERM-089's As built note, where the hard limit allows.
3. Another number between them, with its reason.

The bug files give no recommendation on the number. The critique's concern with a very high limit is a driver that
closes or walks every possible descriptor up to it, which nobody has seen here.

Left open with the number:

- Whether the hard limit is set too, or only the soft one. With only the soft one, a driver can raise its own.
- What happens when uniterm's hard limit is below the number, so the launcher cannot set it. The limit would then
  differ with how uniterm was launched. The start can fail with the reason, or go on with the lower limit and say so.
- Where the number is stated. `docs/scripting.md` describes a driver's start, and the interface guidelines ask that
  what a program receives is documented there.

### 7. Whether the launcher states anything else a driver inherits

This would add scope. The bug files raise only the open-file limit.

A driver also inherits state that `ExecTransport.spawn` does not set, such as the file creation mask and the other
resource limits. Whether any of them differs from a plain start was not traced.

1. No addition. The launcher sets the open-file limit and nothing else.
2. Trace what else a driver inherits, and bring each one to the user as its own decision, as `CLAUDE.md` "Applet
   Attributes" asks.

## Risks

- **A launcher stuck on SMB cannot be ended, and they add up** — likelihood: medium on a dead SMB server, impact: low
  to medium. Mitigation: M1 measures it before question 5 is settled.
- **The launcher holds a quit, as a stuck read does** — likelihood: low, impact: high. A stuck lookup helper did not
  hold uniterm. A launcher was not tried. Mitigation: M1 tries it on NFS and SMB before anything is built on the
  launcher.
- **A failed start is reported later, or less exactly, than today** — likelihood: medium, impact: low. Today the pane
  says which program did not start, and why, in the same step. Mitigation: question 4, option 1 keeps the step and the
  reason.
- **A program runs after its approval ended** — likelihood: low, impact: high. Mitigation: question 2. Until it is
  settled this risk has no mitigation.
- **The child guard loses track of a driver** — likelihood: low, impact: medium. Its registration names a process by
  ID and start time. Mitigation: M1 checks both across the launcher's last step.
- **A driver that relied on the raised limit runs out of descriptors** — likelihood: low, impact: medium. No such
  driver is known. Mitigation: the number is stated in `docs/scripting.md`, and question 6 decides whether a driver may
  raise its own.
- **One more executable to build, sign, and bundle** — likelihood: high, impact: low. Accepted: the user chose a
  launcher. `make check` fails without its entries in `scripts/ui-test-map.txt`, as `CLAUDE.md` "Test Scope" says.

## Milestones

Only the measuring milestone is written. The open questions decide the rest, and the review that settles them adds
those milestones.

### M1: What a stuck launcher holds

**Status:** NOT STARTED

Answers what questions 4 and 5 rest on, with a stand-in for the launcher, in the test VM.

- Whether SIGKILL ends a process stuck in a change of folder, and one stuck starting a program, on a frozen NFS share
  and a frozen SMB share, is recorded in the As built block
- Whether uniterm quits and starts again while such a process is stuck, on each kind of share, is recorded there
- Whether a process keeps its ID, its group, and its start time when it replaces itself with another program is
  recorded there
- The open-file limit of the running app, and of a driver it starts today, is recorded there

## Decision Log

- 2026-12-31: The user chose a proposal that designs a launcher. A small bundled launcher changes folder and runs the
  program, so no thread of uniterm's can get stuck.
- 2026-12-31: The user chose a fixed, stated open-file limit for a driver, the same however uniterm was launched, set
  by the launcher. Helpers keep the raised limit, and the code says so. The number is left to this proposal.
- 2026-12-31 (new-proposal): the exec wire, the package read, the open file a helper passes, and automatic retries are
  outside this proposal.
- 2026-12-31 (new-proposal): the triage's recommendation of 2026-12-30 for the pane is recorded under question 1 as a
  recommendation. No other open question carries one, since the bug files give none.
- 2026-12-31 (new-proposal): question 7 is an addition the bug files do not raise. It lists "no addition" first.

## References

- [A drive that stops answering just before a driver starts freezes uniterm](../bugs/20261226-a-drive-that-stops-answering-just-before-a-driver-starts-freezes-uniterm.md),
  with the VM run of 2026-12-29, the triage, and the critique of 2026-12-30
- [Drivers and helpers inherit the open file limit that libghostty raises](../bugs/20261228-drivers-and-helpers-inherit-the-file-limit-libghostty-raises.md)
- [Reading a driver's package on a dead drive holds one of Swift's shared threads](../bugs/20261227-reading-a-driver-package-on-a-dead-drive-holds-a-shared-thread.md)
- [uniterm cannot finish quitting while a read is stuck on an SMB share](../bugs/20261228-uniterm-cannot-finish-quitting-while-a-read-is-stuck-on-smb.md)
- ADR-05 P4, ADR-07 P2, ADR-08 P1, ADR-10 P2 and C1, and ADR-14 P11
- UTERM-004 "Exec launch context", UTERM-089 "ADR Deviations", and UTERM-091 "Every file call of uniterm's own moves"
- `CLAUDE.md`, "Applet Attributes", "Retries", and "Test Scope"
- `docs/interface-guidelines.md`, "Shared Pieces", and `docs/scripting.md` on a driver's launch folder
