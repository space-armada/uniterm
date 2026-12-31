# The scripting doc says `each-event` raises where it returns

**Status:** proposed. The `:timeout` sentence is corrected. [UTERM-093](../proposals/UTERM-093-one-shape-for-the-janet-event-readers.md) decides the `:hidden-kind` claim.
**Estimate:** small; one open design call, whether a `:stop-on` kind the program cannot see raises `:hidden-kind`. The
`:timeout` sentence has no open call. See "Triage 2026-12-30"
**Purpose:** the doc's sentence tells a script author what `wait-for` and `each-event` answer and raise, per
`docs/scripting.md:1299-1303`, and `each-event` stops on its handler, its `:stop-on` kind, or its deadline, per
`spec/proposals/UTERM-019-browser-automation.md:662-663`
**Reach:** a script author who writes an `each-event` loop from "Events and Frames" in `docs/scripting.md`. A quiet
deadline is enough to meet the `:timeout` sentence. A misspelled `:stop-on` kind, or one the program's permissions hide,
meets the missing check. No example in `examples/` calls `each-event`

## Observed

`docs/scripting.md` says that `wait-for` and `each-event` each raise `:timeout`, and `:hidden-kind` when the program
cannot see the kind. `each-event` does neither. It returns `:deadline` when its time passes, as its own docstring says.
It never checks its `:stop-on` kind.

## Who hits it

A script author who follows the doc and waits for a `:timeout` failure. A `:stop-on` kind that is misspelled, or that the
program may not see, never stops the loop. The call then runs to its deadline, 30 seconds unless given, and answers
`:deadline`, with no hint of the cause.

## Cause

`each-event` in `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c` has no check like the one at the top of `wait-for`.
The sentence in "Page Events" of `docs/scripting.md` covers both helpers with one list.

## Fix

The sentence about `:timeout` is wrong for `each-event` and needs correcting. Whether a `:stop-on` kind the program cannot
see should raise `:hidden-kind` at once changes a script-facing answer, so the user decides it. Decide it with
[the two event readers' shape](20261224-the-two-janet-event-readers-are-shaped-differently.md).

## Triage 2026-12-30

### Confirmed

The paths are `docs/scripting.md` and `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`. Nothing was built or run
today. The helpers and their test class have no commit since 2026-12-28.

- `docs/scripting.md:1301-1303` says "Each takes a deadline in milliseconds, and raises `:timeout`, `:hidden-kind`".
- `each-event`, lines 3089-3090, sets the outcome to `:deadline` when its time passes. It raises no failure.
  `ScriptBrowserJanetTests.swift:561`, under `Packages/UnitermKit/Tests/ScriptRuntimeTests/`, asserts that. The class
  passed in the VM on 2026-12-29, as
  [the two event readers' shape](20261224-the-two-janet-event-readers-are-shaped-differently.md) records.
- `each-event` never compares `:stop-on` with the reader's `:kinds`. Line 3098 only compares it with each event's kind.
  `wait-for` does check, at lines 3066-3067. No test covers a hidden `:stop-on` kind.
- `:deadline` is optional in `each-event`, and 30000 when not given. The doc's "Each takes a deadline" does not say so.

The helper came first, in "Let a controller wait for its browser tabs' page events and list their frames". The doc
sentence came later, in "Record the controllers' missing bound across calls, and say on each sheet what the browser
powers reach together". So the cause the report cites has not been fixed.

### What records the present behavior

- The docstring of `each-event`, line 3080, says it returns `:stopped` or `:deadline`. It names no `:hidden-kind`.
- `spec/proposals/UTERM-019-browser-automation.md:662-663` says the same of the outcomes. The log entry at lines
  1886-1888 that records how `each-event` stops is marked autonomous. Neither is credited to the user.
- No proposal or ADR entry says whether a hidden `:stop-on` kind raises. Only the doc sentence says that it does.

### What stands apart, and what waits

[The two event readers' shape](20261224-the-two-janet-event-readers-are-shaped-differently.md), "Critique 2026-12-30",
lists two calls that touch this bug.

Stands apart from both:

- The doc is wrong today about `:timeout`. It can say that `wait-for` raises `:timeout`, and that `each-event` returns
  `:stopped` or `:deadline`, with a default deadline of 30000. The docstring, UTERM-019, and the test all agree.
- The same edit can give `:hidden-kind` to `wait-for` alone, which is true today. It withdraws the doc's claim for
  `each-event` until the call below is made. No test can fail on a doc-only edit.

Waits on the call whether a hidden `:stop-on` kind raises:

- A check in `each-event`, its docstring, a test, and the doc sentence again if the answer is to raise. Raising is the
  recommendation. It matches `wait-for`, and `docs/interface-guidelines.md:119-121` asks sibling commands to take the
  same shape. It does change an answer: a script that passes such a kind and stops by `:stop` would now fail.

Waits on the call whether a loop's passed time returns or raises:

- Nothing in the code here. If that call picks a raise, the corrected `:timeout` sentence changes with it.

## Critique 2026-12-30

A second reading upheld the report, by reading the doc and the code. Nothing was run. It found no user answer, ADR, or
Decision Log entry on the open call. Line 661 of UTERM-019 lists `:hidden-kind` as a kind of failure and ties it to no
helper.

It corrects two points of the triage above.

The edit that gives `:hidden-kind` to `wait-for` alone should not land ahead of the call. The doc sentence is the only
text that promises the check for `each-event`. Taking the claim out before the call is made withdraws that promise. So
the `:hidden-kind` claim stays as it is, and this bug stays open for it.

"No test can fail on a doc-only edit" is wrong. `ProgramBudgetDocsTests.swift`, lines 12-19, and
`CommandLineToolDocsTests.swift`, lines 14-22, read sections of `docs/scripting.md` and assert on their text. A test
of the "Page Events" sentence in that style fails before the edit and passes after. It holds the wording only. The
comment in `ProgramBudgetDocsTests` says such a test cannot prove a sentence true. The assertion at line 561 of
`ScriptBrowserJanetTests.swift` passes already, so it cannot be the failing test.

The part with no open call is the `:timeout` sentence: `wait-for` raises `:timeout`, and `each-event` returns
`:stopped` or `:deadline`, with a deadline of 30000 when none is given. The docstring at line 3080, UTERM-019 at lines
662-663, and the test all agree. A later answer in the event readers bug may change it again, and that does not make
today's sentence right.

[each-event never stops on a dialog-opened event](20261230-each-event-never-stops-on-a-dialog-opened-event.md) is in
the same function, and a check for a hidden kind edits it too.

Not checked: how the app fills the reader's `:kinds`.

## Note, 2026-12-31

The user chose on 2026-12-31 that a proposal designs the event readers' one shape, in
[the two Janet event readers are shaped differently](20261224-the-two-janet-event-readers-are-shaped-differently.md).
That proposal carries this bug's open call, whether a hidden `:stop-on` kind raises. The doc's `:timeout` sentence is
corrected ahead of it.

The proposal is [UTERM-093](../proposals/UTERM-093-one-shape-for-the-janet-event-readers.md).

## Partly fixed, 2026-12-31

"Say that each-event returns where wait-for raises, in the scripting doc" corrects the `:timeout` sentence. The doc now
says that `wait-for` raises `:timeout`, and that `each-event` returns `:stopped` or `:deadline`, with a deadline of
30000 milliseconds when none is given. `BrowserEventReaderDocsTests` holds the wording.

What stays open is the `:hidden-kind` claim for `each-event`, which the doc still makes and the helper does not keep.
UTERM-093 decides it.
