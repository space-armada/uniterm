# An interrupted REPL entry leaves its fibers in Janet's task table

**Status:** fixed 2026-12-11
**Fixed:** 2026-12-11
**Estimate:** medium; one design decision, how a dead fiber leaves Janet's private task table. The user chose to drain
dead fibers through the loop on 2026-12-11. See "Fix note".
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

The fix is in `forget_fiber` and `abandon_form`, in `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`. The
vendored `janet.c` is unchanged.

- `forget_fiber` kills the fiber first, then schedules it with a live task. It no longer bumps `sched_id` after the
  schedule, so the task is not stale.
- `janet_loop1` tries to resume the dead fiber. The resume fails at once, and the loop's own
  `janet_table_remove` drops the fiber from `active_tasks`.
- The loop reports a failed resume with a stack trace, unless the fiber has a supervisor channel that takes errors.
  `abandon_form` makes one throwaway channel per interrupt and gives it to each forgotten fiber. Nothing reads it.
  Once the loop is done, each fiber lets go of the channel, so the collector can free it.

Observable change: `(length (ev/all-tasks))` is the same before and after an interrupted entry.

A correction to the triage above. It says the root flag keeps the collector from freeing a leaked fiber. That is
wrong. `janet_collect` marks the queued tasks, the timers, and the roots. It never marks `active_tasks`, and nothing in
the collector reads the root flag. So a stale entry does not keep its fiber alive. It can name a fiber the collector
has freed. `abandon_form` reads every entry at the next interrupt and wrote to each one. So the old code could write
to freed memory after a collection. This is by trace of `janet.c`. No run showed a crash.

The fix leans on the order of `janet_loop1` in the vendored Janet. A Janet bump that changes that order fails the
regression test.

Test: `testCtrlCDuringAnEntrysWaitLeavesNoFiberInTheTaskTable` in
`Packages/UnitermKit/Tests/ScriptHostTests/ScriptEventLoopTests.swift`. It read 2 against 0 before the fix and passes
after it. It also checks that standard error holds no "cannot resume" line.
