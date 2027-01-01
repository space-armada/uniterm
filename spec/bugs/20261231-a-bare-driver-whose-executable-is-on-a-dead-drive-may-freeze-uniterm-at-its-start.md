# A bare driver whose executable is on a dead drive may freeze uniterm at its start

**Status:** open
**Observed:** 2026-12-31, while a driver's start folder lookup was given its limit
**Validation:** not confirmed. Read in part of the code, not run. No frozen drive was tried
**Purpose:** a drive that stops answering never freezes uniterm, per `spec/adr/ADR-07-failure-isolation.md` and the
user's answers of 2026-12-31 on what ends a driver's Run.
**Reach:** unproven. A person who presses Run for a driver that is a bare executable, not a package, when the
executable sits on a drive that has just stopped answering and the start folder still answers.

## Observed

`begin` creates the `ExecDriverChannel` on the main thread, and the channel spawns the driver with `posix_spawn`, in
`Packages/UnitermKit/Sources/ExecDriver/ExecTransport.swift`. Nothing looks the executable up first. A spawn of a
file on a drive that does not answer would wait in the kernel, on the main thread.

The package's lookup and read, and the start folder's lookup, each have a limit now. This spawn has none.

## Fix

Not designed. First confirm the wait with a held lookup. Then the executable gets the same 5 second lookup the start
folder has, before the spawn, and the spawn leaves the main thread.
