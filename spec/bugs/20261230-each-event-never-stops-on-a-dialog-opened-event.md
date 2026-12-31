# `each-event` never stops on a `dialog-opened` event named in `:stop-on`

**Status:** open
**Observed:** 2026-12-30, by reading the helper beside the doc sentence about what `each-event` raises
**Validation:** read in the code. Not run in a script or a test
**Purpose:** `each-event` ends once an event of the `:stop-on` kind has been handled, per its docstring in
`Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`, at line 3080: "until the handler returns :stop, an event of kind
:stop-on has been handled, or :deadline milliseconds" pass
**Reach:** unproven; a script author who passes `:stop-on "dialog-opened"` to `browser/each-event`, to end a loop when a
page opens a dialog. The call is documented and takes any kind. No example or test was found that passes that kind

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
