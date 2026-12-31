# A terminal and the app can wait on each other's full queues

**Status:** open
**Validation:** traced through the Ghostty source by two readers, not reproduced
**Triaged:** 2026-12-30 (not reproduced; see investigation notes)
**Purpose:** the app stays usable whatever its terminals' programs do. `spec/adr/ADR-08-ui-responsiveness.md:14`, P1:
"The main thread never waits on work whose duration uniterm does not bound."
**Reach:** unproven. A program's output would have to fill both queues while the user acts on that terminal, and no
program or use has been shown to do it. See "Investigation notes".

## Observed

By the code, uniterm can hang for good with no tab closing. It needs two full queues at once:

1. The app's mailbox is full, and a terminal's IO thread waits for room in it. The `commands_changed` message, which
   `012-command-api.patch` added, is one such push. Only the main thread empties this mailbox.
2. That terminal's own mailbox is full, and the main thread waits for room in it, in `queueIo`. Only the IO thread
   empties that one.

Nobody has shown that a program can bring both about together. That is the first thing to check.

## Expected

The main thread never waits on a thread that waits on the main thread.

## Related

[Closing a tab can hang the app](20261222-closing-a-tab-can-hang-the-app-while-a-program-floods-it.md) had the same kind
of wait, during a close. Its fix acts only on a closing terminal, so it does not cover this.

## Fix

Not designed. First try to reproduce it with a program that floods titles and queries while text is pasted.

## Investigation notes, 2026-12-30

Traced on the pinned Ghostty source with the patches read beside it. Nothing was built or run. A repro needs a new
test, which this triage did not write. Line numbers in Ghostty files are the unpatched source's.

The cause is still there. `014-close-under-a-flood.patch` drops pushes only for a closing surface, and closes a
terminal's mailbox only as its IO thread exits. A push from an open surface still waits forever, and so does the main
thread's send in `src/termio/mailbox.zig:95`. `015-replay-text.patch` touches neither.

The hang needs all of these at once:

1. The app mailbox is full. It holds 64 messages for all terminals, and drains only in the main thread's tick
   (`src/App.zig:273`). So the main thread is behind, under a flood such as titles.
2. Terminal A's IO thread waits for room in it. Most app messages come from A's reader thread, which does not count.
   The IO thread's own waiting pushes are these:
   - `password_input`, when the program changes echo or line mode, and `child_exited`. Both are upstream
     (`src/termio/Exec.zig:385` and `:288`), so the hang does not depend on `012-command-api.patch`.
   - `commands_changed`, only when the IO thread handles a resize, Clear Screen, a scroll, or a prompt jump and the
     commands in view changed. One per terminal can be pending.
3. A's mailbox of 64 messages is full. A's reader thread can fill it with replies to a flood of queries, such as
   `ESC [ c`. A reader that waits on a title cannot fill it, so the titles of step 1 likely come from another terminal.
4. The main thread then sends one message to A before its next tick, such as a key, a focus change, or a resize.
   The tick is queued on the main queue (`GhosttyCallbacks.swift:91`), so an event ahead of it can do this.

"Text is pasted" alone does not fill A's mailbox, since a paste is a few messages at most. It can be the one send of
step 4. A repro should flood queries in A and titles in a second terminal, change A's echo mode in the flood, hold the
main thread busy, then send text to A.

No recorded decision covers this wait. UTERM-047 records that a full app mailbox makes the sender wait and drops
nothing (`spec/proposals/UTERM-047-rate-limit-status-per-source.md:448`, a trace note, and `:779`, marked autonomous).
Those are about flood cost, not this cycle. The Zig test "cancel leaves a push with another flag waiting until there
is room", in `014-close-under-a-flood.patch`, asserts that an open surface's push waits. No test covers this hang. The
close tests are in `TerminalSessionIntegrationTests.swift`, from line 1368.
