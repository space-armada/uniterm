# An interrupted REPL entry leaves its fibers in Janet's task table

**Status:** fixed 2026-12-11
**Fixed:** 2026-12-11
**Estimate:** medium; one design decision, how a dead fiber leaves Janet's private task table. The user chose to drain
dead fibers through the loop on 2026-12-11. A removal call patched into Janet replaced the drain the same day, after
the user asked which fix was more robust. See "Fix note".
**Observed:** 2026-12-07, while fixing `20261206-ev-sleep-returns-at-once-in-scripts.md`

## Observed

When Ctrl-C ends a REPL entry that is waiting on the event loop, the host abandons the entry's fibers. It marks each one
dead and stale, so none runs again and Janet's loop drops its timers. But the fibers stay in Janet's `active_tasks`
table, since only the loop removes a task, and only after the task runs. Each interrupted entry adds its fibers to the
table for the rest of the REPL's life.

A script run is not affected, since an interrupt ends the run.

## Fix

Remove each abandoned fiber from `active_tasks` when the host abandons it. The table is in Janet's VM state, so the
fix needs a public call that removes a task, or a way to reach the table from the host. Do not edit the vendored
`janet.c`.

## Repro

In a REPL, run `(ev/spawn (ev/sleep 30))` and press Ctrl-C, many times over. Then `(length (ev/all-tasks))` grows by
the abandoned fibers each time.

## Triage 2026-12-10

The leak is real by trace. No test was run.

- `forget_fiber` in `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c` calls `janet_schedule`. That puts the fiber in
  `active_tasks` and sets its root flag. It then bumps `sched_id`, so the queued task is stale.
- `janet_loop1` in `janet.c` pops the stale task and takes `continue` before the `janet_table_remove` that follows a
  resume. Only the deadline-timer path removes a task without a resume. A sleep timer is not that path.
- So the fiber stays in the table, and the root flag keeps the garbage collector from freeing it.

Test that would show it today. In `Tests/ScriptHostTests/ScriptEventLoopTests.swift`, beside
`testCtrlCDuringAnEntrysWaitReturnsToAWorkingPrompt`. Print `(length (ev/all-tasks))` in an entry. Interrupt an entry
that runs `(do (ev/spawn (ev/sleep 0.6)) (ev/sleep 30))`. Print it again. The test compares the two counts, since the
baseline is not known to be 0. Today the second is larger. After a fix they are equal. The count is visible through the
real REPL output, so no product API is needed. The test has not been run.

Why it is not a small fix. The table is private to `janet.c`. The bug forbids editing the vendored file. The public API
has no call that removes a task. The ways forward are not equal:

- Edit the vendored `janet.c` to add a removal call, and update `janet.pin`.
- Schedule each dead fiber again without bumping `sched_id`, with a throwaway supervisor channel. The loop then removes
  it after the failed resume. It depends on the loop's internals and on the channel's flags.
- Tear down and rebuild the VM after an interrupt. It drops REPL state.

Each option changes what the host owns. That is a decision for the user.

## Fix note (2026-12-11)

Reproduced before the fix. A probe printed `(length (ev/all-tasks))` in a REPL. It read 0 at first, and 6 after three
interrupted `(do (ev/spawn (ev/sleep 0.6)) (ev/sleep 30))` entries. Each interrupt left two fibers.

The fix adds a removal call to Janet, as a carried patch. It drops the "Do not edit the vendored `janet.c`" rule in
"Fix" above. The vendored file is still never edited by hand.

- `ThirdParty/janet-patches/001-forget-task.patch` adds `janet_ev_forget_task` to Janet's `ev.c` and `janet.h`. It
  removes one fiber from `active_tasks`.
- `scripts/vendor-janet.sh` applies the patches in `ThirdParty/janet-patches` before Janet's make builds the
  amalgamation. `janet.pin` records the hashes of the patched `janet.c` and `janet.h`, and one hash over the patches.
  A patch that no longer applies stops the script. A patch changed without a rerun fails `make check-janet-vendor`.
- `forget_fiber` in `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c` calls `janet_ev_forget_task` after it kills
  the fiber. Nothing else in the host changed.

Observable change: `(length (ev/all-tasks))` is the same before and after an interrupted entry.

A first fix ran each dead fiber through the loop, so the loop's own removal dropped it. It worked, but it leaned on
the order of `janet_loop1` and needed a throwaway supervisor channel. The patch replaced it.

A correction to the triage above. It says the root flag keeps the collector from freeing a leaked fiber. That is
wrong. `janet_collect` marks the queued tasks, the timers, and the roots. It never marks `active_tasks`, and nothing in
the collector reads the root flag. So a stale entry does not keep its fiber alive. It can name a fiber the collector
has freed. `abandon_form` reads every entry at the next interrupt and writes to each one. So the old code could write
to freed memory after a collection. This is by trace of `janet.c`. No run showed a crash.

Test: `testCtrlCDuringAnEntrysWaitLeavesNoFiberInTheTaskTable` in
`Packages/UnitermKit/Tests/ScriptHostTests/ScriptEventLoopTests.swift`. It read 2 against 0 before the fix and passes
after it. It also checks that standard error holds no "cannot resume" line.

The fix covers the fibers the host abandons. A fiber that parks without an interrupt can still leave a stale entry.
See `20261211-task-table-can-name-a-collected-fiber.md`.
