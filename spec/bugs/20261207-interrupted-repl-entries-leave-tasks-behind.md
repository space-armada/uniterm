# An interrupted REPL entry leaves its fibers in Janet's task table

**Status:** open
**Estimate:** medium; needs design. Janet has no public call that removes a task, so the fix is a decision. See
"Triage 2026-12-10".
**Observed:** 2026-12-07, while fixing `20261206-ev-sleep-returns-at-once-in-scripts.md`
**Validation:** traced in code twice, 2026-12-07 and 2026-12-10. Not run. No test has shown the symptom yet.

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
