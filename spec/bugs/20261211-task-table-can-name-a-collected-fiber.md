# Janet's task table can name a fiber the collector has freed

**Status:** open, not confirmed
**Validation:** not confirmed. Traced in the vendored `janet.c`. No run showed a crash or a bad read.
**Observed:** 2026-12-11, while fixing `20261207-interrupted-repl-entries-leave-tasks-behind.md`

## Observed

Janet keeps every scheduled fiber in `active_tasks`, a table in its VM state. `janet_collect` marks the queued tasks,
the timers, and the roots. It does not mark `active_tasks`, and freeing a fiber does not remove its entry. The only
removals are in `janet_loop1`, after a resume that leaves the fiber unable to resume, and for a dead fiber's timer.

So a fiber that parks for good keeps its entry after the collector frees it. `(ev/spawn (ev/take (ev/chan)))` makes
one. The fiber waits on a channel that only the fiber names. The loop has nothing left to do, so the entry ends. Once
nothing names the fiber, a collection frees it, and its entry stays.

Two readers then touch the freed fiber:

- `abandon_form` in `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c` calls `ev/all-tasks` at every Ctrl-C that
  ends a waiting entry. It schedules and kills each fiber in the list, which writes to it.
- A script or a REPL user who calls `(ev/all-tasks)` gets the freed fiber as a value.

The fix for interrupted entries does not cover this. It removes the entries of fibers the host abandons. A fiber that
parks without an interrupt is never abandoned.

## Repro

Not run. In a REPL, enter `(ev/spawn (ev/take (ev/chan)))`, then another entry, then `(gccollect)`. Then enter
`(ev/sleep 30)` and press Ctrl-C. The walk in `abandon_form` reaches the freed fiber. Freed memory often still reads
as before, so a crash may need an allocator that poisons freed blocks, such as a build with the address sanitizer.

## Options

- Mark `active_tasks` in Janet's collector, with a carried patch in `ThirdParty/janet-patches`. A parked fiber then
  lives until something removes its entry, so the table grows by each one. This needs a rule for when a parked fiber
  leaves the table.
- Remove a fiber's entry when the collector frees it, with a carried patch. The table then never names a freed fiber,
  and a parked fiber that nothing names is still collected.
- Stop reading `ev/all-tasks` in `abandon_form`, and track the entry's fibers in the host. This leaves a script's own
  `(ev/all-tasks)` call exposed.

This is Janet's own behavior, so it may be worth reporting upstream once a run confirms it.
