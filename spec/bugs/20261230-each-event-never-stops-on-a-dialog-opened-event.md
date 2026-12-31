# `each-event` never stops on a `dialog-opened` event named in `:stop-on`

**Status:** open
**Observed:** 2026-12-30, by reading the helper beside the doc sentence about what `each-event` raises
**Purpose:** `each-event` ends once an event of the `:stop-on` kind has been handled, per its docstring in
`Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`, at line 3080: "until the handler returns :stop, an event of kind
:stop-on has been handled, or :deadline milliseconds" pass
**Reach:** a script author who passes `:stop-on "dialog-opened"` to `browser/each-event`, to end a loop when a page opens a
dialog. The docstring offers `:stop-on` for an event kind, and `docs/scripting.md:1333` names `dialog-opened` as one. No
example or test passes that kind to `each-event`
**Estimate:** small in code. One open design decision, the call with no `:on-dialog` handler. See "Triage 2026-12-31"

## Observed

A loop that names `dialog-opened` as its `:stop-on` kind does not stop when a dialog opens.

- With an `:on-dialog` handler, the handler runs and the loop goes on until its deadline, and answers `:deadline`.
- With no `:on-dialog` handler, the loop raises `:dialog`, as it does for any dialog.

## Cause

In `each-event`, at lines 3094-3099 of `uniterm_janet.c`, an event of kind `dialog-opened` takes its own branch: it
goes to `on-dialog`, or raises. The comparison with `:stop-on` sits in the other branch, so a dialog event never
reaches it.

## Repro

1. Open a reader on a tab with the `dialog-opened` kind among its kinds.
2. Call `(browser/each-event reader handler :stop-on "dialog-opened" :on-dialog (fn [event] nil) :deadline 5000)`.
3. Have the page open a dialog.

Expected, by the docstring: the loop answers `:stopped` once the dialog event is handled.

Actual, by the code: the loop answers `:deadline` after 5 seconds.

## Fix

Compare the event's kind with `:stop-on` after `on-dialog` has handled it, and stop then. A test goes beside the
`each-event` cases in `ScriptBrowserJanetTests.swift`.

One design call: with `:stop-on "dialog-opened"` and no `:on-dialog` handler, the loop either raises `:dialog` as
today, or stops with `:stopped`. The docstring does not say.

[The two Janet event readers are shaped differently](20261224-the-two-janet-event-readers-are-shaped-differently.md)
holds the open calls about how `each-event` stops, so this is best settled with it.

## Note, 2026-12-31

[UTERM-093](../proposals/UTERM-093-one-shape-for-the-janet-event-readers.md) carries this fault and its design call.

## Triage 2026-12-31

The bug reproduces. The vendored Janet was built with the Command Line Tools' `cc`, and the helper source taken from
`uniterm_janet.c` ran against a stubbed `send-command` that reported one `dialog-opened` event. With `:on-dialog` and
`:deadline 500`, `each-event` answered `:deadline`. With no handler it raised `:dialog`. It was not run in the app or
against a real page, and no package test ran.

It is UTERM-093's work. That draft's settled decision, recorded as the user's on 2026-12-31 at lines 130-136, says the
proposal carries the `dialog-opened` event that never stops a loop. It is not built separately.

- With an `:on-dialog` handler there is one answer: compare the kind after the handler runs, and stop. UTERM-093 says
  the same at lines 112-116.
- With no handler, UTERM-093 leaves the call open, at lines 266-271. Raising carries the dialog event, so the script
  still has the ID that `answer-dialog` needs. Returning `:stopped` as the listed option words it drops that ID, since
  the event has left the queue. `wait-for` treats a dialog it was asked for as the awaited event and returns it, since
  `take-matching` tests the kind before the dialog branch, at lines 3027-3030. A third choice that the proposal does not
  list follows that: give the event to the loop's handler, then stop.

The past-tense rename of the browser's events does not change this bug. `dialog-opened` is not one of the nine names.
The rename adds a refusal of retired names in the same function.

