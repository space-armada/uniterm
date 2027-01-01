# `each-event` never stops on a `dialog-opened` event named in `:stop-on`

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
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


## Critique 2026-12-31

A second reading upheld the report and ran the scratch build again, with the same two results. The app's side was a
stub, so the runs show the helper alone. Nothing was run in the app or against a real page.

- The confirmed fault is the case with an `:on-dialog` handler. No doc, test, or decision exempts a dialog from
  `:stop-on`. Its fix rests on this file's "Fix" section and on the docstring, which sends a dialog to `:on-dialog`.
- The case with no handler is weaker as a bug. The docstring says a dialog "with no handler raises a :dialog failure",
  with no exception, and UTERM-019, lines 657-658, says so for any wait. Today's raise follows that text. The other
  two choices each need a new exception written into it.
- The `wait-for` precedent is partial. `take-matching` tests the awaited kind first, so `wait-for "dialog-opened"`
  returns the dialog even when `:on-dialog` is given, and never calls that handler. Followed in full it would send the
  dialog to the loop's handler in both cases, against the first point. So the third choice is a hybrid: the loop's
  handler gets a dialog only when `:stop-on` names it and no `:on-dialog` is given.
- A plain `:stopped` loses the dialog's ID, since the event leaves the queue before the branch runs. Raising and the
  third choice both keep it.
- The Reach line lacks one condition: the program must hold `browser-script`, or the kind is hidden. That case is
  UTERM-093's own `:hidden-kind` question.
- The return value of `:on-dialog` is ignored today, and the docstring gives `:stop` only to `handler`. The fix leaves
  that alone.
- UTERM-093 says of both `each-event` faults "Neither was run in a script or a test", and this one now has a stubbed
  run. Its open question lacks the third choice, which so far is only in this file.
- The two sibling bugs UTERM-093 carries are `proposed`. This one is still `open`, though the proposal's settled
  decision, at lines 130-136, names it.

## Decided 2026-12-31, on a dialog with no handler

The user answered on 2026-12-31: when `:stop-on` names `dialog-opened` and no `:on-dialog` is given, the loop's own
handler gets the dialog event, and the loop then stops. With an `:on-dialog` handler, the kind is compared after that
handler runs, and the loop stops. No design call is left open for this fault. The rest of the readers' shape stays
with UTERM-093, whose open question gains this answer.

## Fixed, 2026-12-31

`each-event` now compares every handled event's kind with `:stop-on`, a dialog event too. A loop with
`:stop-on "dialog-opened"` answers `:stopped` once a dialog is handled. With an `:on-dialog` handler, that handler takes
the dialog, as before. With none, the loop's own handler gets the dialog event, with the ID that `answer-dialog` needs,
where the loop raised `:dialog`. A dialog that `:stop-on` does not name, with no `:on-dialog`, still raises.

Files changed:

- `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`: the helper and its docstring.
- `Packages/UnitermKit/Tests/ScriptRuntimeTests/ScriptBrowserJanetTests.swift`: three cases. The two for a named dialog
  failed before the fix.
- `docs/scripting.md`: "Page Events" and the note under the helper table.

`ScriptBrowserJanetTests`, `BrowserEventReaderDocsTests`, `ScriptFunctionDocsTests`, and `ScriptLintTests` passed in the
VM, 81 tests. Nothing was run in the app or against a real page.
