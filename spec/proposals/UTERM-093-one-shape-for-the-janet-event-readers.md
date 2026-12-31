# UTERM-093: One Shape for the Janet Event Readers

**Status:** draft
**Created:** 2026-12-31
**Updated:** 2026-12-31

## Dependencies

- No proposal. Two decisions the user made on 2026-12-31, recorded in bug files, change the same code. This proposal
  builds on them and does not redesign them.
  - Every message names a place as `pane-id`, `window-id`, and `tab-id`, per
    [some messages say pane and window where the rest say pane-id](../bugs/20261224-some-messages-say-pane-and-window-where-the-rest-say-pane-id.md).
    A command event then carries `:pane-id` and `:window-id`. That rename and this proposal both edit line 2847 of
    `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c` and the docstring of `next-command`.
  - The browser's nine page events take past-tense names, with an old name refused by name, per
    [the canvas click event is not in the past tense](../bugs/20261224-the-canvas-click-event-is-not-in-the-past-tense.md).
    A script names those kinds to `wait-for` and to `:stop-on`. `await-debug-result` waits for the kind `debugger`,
    which becomes `debugger-changed`.

## Impacts

- UTERM-019 "Helper names" — it records the shapes of `wait-for`, `each-event`, and the `await-` helpers, string
  kinds, the `:timeout` failure, and how `each-event` stops. Every open question below can change that text. The
  proposal is implemented, so it takes a "Superseded in part" marker and a Decision Log entry.
- UTERM-024 "Names" — it records the shapes of `next-command` and `each-command`, the nil on a passed timeout, and
  keyword names. Its Decision Log entry of 2026-12-01 records the stop rule and the wait with no timeout. The same
  marker and entry apply.
- `docs/interface-guidelines.md`, "Script and Program Interfaces" — the settled shape becomes a line there, in the
  same change that builds it.

## ADR Deviations

- ADR-13 P1, P2, and P3 under C1: the Janet scripting API is at version 0, as `uniterm/api-version` reports, so a
  changed reader lands in place, with no new version. C1 still holds an older script's call to its old meaning or a
  refusal. "How an old script meets a changed function" below is open on how.

## Summary

Janet has two families of event readers. `next-command` and `each-command` read the events of the commands a
controller declared. `wait-for`, `each-event`, and the seven `await-` helpers of `uniterm/browser` read a browser
tab's page events. The two families differ in how a time limit is named and passed, what happens when it passes, what
a loop takes, how a loop stops, and what names an event. This proposal designs one shape for both.

It also carries two faults of `each-event`, which the same design settles. A `:stop-on` kind the program cannot see
is never checked. A `dialog-opened` event never stops a loop that names it.

## Motivation

ADR-17 P3 says an interface that a script or a program uses names the same thing by the same word and handles it the
same way throughout. A survey of uniterm's interfaces against P3 on 2026-12-24 found that the two readers do not. The
research is in three bug files:

- [The two Janet event readers are shaped differently](../bugs/20261224-the-two-janet-event-readers-are-shaped-differently.md),
  with triages of 2026-12-29 and 2026-12-30 and a critique of 2026-12-30.
- [The scripting doc says each-event raises where it returns](../bugs/20261228-the-scripting-doc-says-each-event-raises-where-it-returns.md).
- [each-event never stops on a dialog-opened event](../bugs/20261230-each-event-never-stops-on-a-dialog-opened-event.md).

### How the two families differ

All line numbers are in `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`, checked on 2026-12-31.

| | Command events | Browser page events |
|---|---|---|
| Wait for one | `(uniterm/next-command reader &opt timeout)`, line 2862 | `(browser/wait-for reader kind deadline ...)`, line 3064 |
| The time limit | optional, by position, named `timeout` | required, by position, named `deadline` |
| When a wait's time passes | returns nil | raises a `:timeout` failure, line 3072 |
| Loop | `(uniterm/each-command reader handlers &opt stop)`, line 2884 | `(browser/each-event reader handler &named ...)`, line 3081 |
| The handler | a struct or table from a command name to a function | one function |
| The stop rule | by position, as `stop` | named, as `:stop-on` |
| What the stop rule accepts | a name, a tuple or array of names, or a function, lines 2875-2880 | one kind, line 3098 |
| The loop's time limit | none | `:deadline`, 30000 when not given, line 3082 |
| When a loop's time passes | does not apply | returns `:deadline`, line 3090 |
| What names an event | a keyword under `:name`, line 2847 | a string under `:kind` |
| Dropped events | raise `:dropped` | go to `:on-drop`, and raise `:dropped` with no handler |

The browser family also takes `:on-dialog`. A command reader has no dialogs.

The seven `await-` helpers are `await-result`, `await-bytes`, `await-find`, `await-cookies`, `await-body`,
`await-debug-result`, and `await-raw-result`. Each takes a `deadline` by position, at lines 3180, 3187, 3194, 3223,
3320, 3496, and 3543. Six of them share `await-handle`, which raises `:timeout` at line 3165. `await-raw-result` raises
it at line 3549. A change to `wait-for` alone would move the difference inside `uniterm/browser`.

What was run: the package tests `ScriptCommandsJanetTests` and `ScriptBrowserJanetTests` ran in the VM on 2026-12-29,
and 50 tests passed. They assert that `next-command` returns nil when its time passes, that `wait-for` raises
`:timeout`, and that `each-event` returns `:deadline`. The other rows were read in the code. Nothing was run in the
app.

### What is intended, and what is not

The two behaviors on a passed time have a reason. A controller polls for a command, so a quiet period is normal.
`examples/presenter/presenter.janet` polls that way at line 1098. A script waits for a page event that it expects, so
a missing one is a failure. That reason does not cover the two words for the limit, or the two ways to pass a stop
rule.

Two rows may not be one thing under P3. A command's `:name` is a name the script declared. A page event's `:kind` is
one of uniterm's event types. The handler struct follows from that, since command names are a known set that
`each-command` checks before it reads.

No source says the differences are intended. UTERM-019 and UTERM-024 record each shape apart, in decisions marked
autonomous, and both predate P3. UTERM-024 says `each-command` calls a handler per event "as UTERM-019's `each-event`
does".

### The two faults of `each-event`

Both were read in the code. The second was also run on 2026-12-31, in a scratch build of the helper against a stubbed
app side: with `:on-dialog` the loop answered `:deadline`, and with no handler it raised `:dialog`. Neither was run in
the app or in a package test.

- `each-event` never compares its `:stop-on` kind with the reader's `:kinds`. `wait-for` does, at lines 3066-3067, and
  raises `:hidden-kind` at once. A `:stop-on` kind that is misspelled, or that the program's permissions hide, never
  stops the loop. The loop runs to its deadline and answers `:deadline`, with no hint of the cause. No test covers a
  hidden `:stop-on` kind. `docs/scripting.md`, lines 1301-1303, is the only text that promises `:hidden-kind` for
  `each-event`.
- A `dialog-opened` event takes its own branch, at lines 3094-3097. The comparison with `:stop-on` sits in the other
  branch, at line 3098. So a loop with `:stop-on "dialog-opened"` and an `:on-dialog` handler runs the handler, goes
  on, and answers `:deadline`. The docstring at line 3080 says the loop ends once "an event of kind :stop-on has been
  handled". With a handler, the fix has one answer: compare the kind after `:on-dialog` has handled the event, and
  stop then. The case with no handler is settled under "A dialog named in `:stop-on` goes to a handler, and the loop
  then stops" below.

The same doc sentence also says `each-event` raises `:timeout`, which it does not. That sentence is corrected ahead of
this proposal and is not part of it.

### Who meets it

A script author who uses both readers, such as one writing a controller that declares commands and also drives a
browser tab it opened. This is traced from the docs and the helpers. No shipped example uses both, and no example in
`examples/` calls `each-event`. No crash, hang, or lost data was found. The harm is that an author who learned one
reader cannot predict the other.

## Design Decisions (Settled)

### The two families take one shape, designed here

The command readers and the browser's page-event readers take one shape. This proposal designs it. It carries the
open design calls of the event readers bug, the seven `await-` helpers, the `:stop-on` kind a program cannot see, and
the `dialog-opened` event that never stops a loop.

**Decided by:** user, 2026-12-31

### A dialog named in `:stop-on` goes to a handler, and the loop then stops

When `:stop-on` names `dialog-opened` and no `:on-dialog` is given, the loop's own handler gets the dialog event, and
the loop then stops. With an `:on-dialog` handler, the kind is compared after that handler runs, and the loop stops.

The event reaches a handler in both cases, so the script still has the ID that `answer-dialog` needs.

Rejected: raising `:dialog`, as the loop does today for any dialog with no handler. Stopping with `:stopped` and
handing the event to nobody, which drops the dialog's ID, since the event has left the queue.

**Decided by:** user, 2026-12-31

## Design Decisions (Open)

The event readers bug carries a line "Chosen 2026-12-24: the two readers take one shape." It cites no answer from the
user, and who made it is not confirmed. The settled decision above is the user's answer of 2026-12-31. By its own
text, the earlier line left every question below open.

Three constraints bear on several questions:

- `docs/interface-guidelines.md`, line 118, says "A command that waits takes its limit as `timeout-ms`." These helpers
  are Janet functions that take the limit by position. Whether the line covers them is not settled.
- Lines 120-121 of the same page say sibling commands in different applets take the same shape and answer the same
  way.
- ADR-13 C1 and UTERM-063 hold an older program's message to its old meaning or a refusal. It is never read with a new
  meaning.

A recommendation appears only where a bug file's critique gives one.

### What a wait does when its time passes

`next-command` returns nil. `wait-for` and the `await-` helpers raise a `:timeout` failure.

- Return nil in both. A poll stays cheap to write. A script that relies on the raise from `wait-for` would carry on
  as if the event came.
- Raise `:timeout` in both. A missed event cannot be passed over. `presenter.janet` would count each quiet poll as a
  failed read and stop, so the example changes with it.
- Keep both behaviors, and settle only the word and the place of the limit. This is the plain option. It rests on a
  poll and an expected event being two things under P3.

No recommendation is recorded.

### Whether the limit is required, and which word names it

The limit is optional and named `timeout` in `next-command`. It is required and named `deadline` in `wait-for` and the
`await-` helpers. In `each-event` it is named `:deadline`, with a default.

- The word: `timeout`, `deadline`, or `timeout-ms`. The third follows line 118 of the interface guidelines, if that
  line covers a Janet function.
- Required in every wait, or optional in every wait. With none, `next-command` waits for an event without end.
  UTERM-019 says every browser wait has a deadline.
- By position in every wait, or by name in every wait.

No recommendation is recorded.

### Whether the seven `await-` helpers change too

- They change with `wait-for`. The limit then has one word and one behavior in all of `uniterm/browser`.
- They stay. A change to `wait-for` alone would then leave two shapes inside one module.

No recommendation is recorded.

### Whether a loop's passed time returns or raises

`each-event` returns `:deadline`, where `wait-for` raises `:timeout`.

- A loop returns a keyword, as today. A loop that ran out of time is then told apart from one that stopped by its
  return value.
- A loop raises `:timeout`, as a wait does.

No recommendation is recorded. The answer follows in part from "What a wait does when its time passes".

### Whether both loops have a time limit

`each-command` has none. `each-event` has `:deadline`, 30000 when not given.

- `each-command` gains an optional limit, and with none it runs until it stops, as today.
- `each-event` loses its default, and with no limit it runs until it stops.
- Both keep what they have. A controller's loop runs for the life of the script, and a page loop waits for something
  expected.

No recommendation is recorded.

### What the loop takes

- A struct of handlers in both, keyed by command name or by event kind.
- One function in both.
- Either in both.
- A struct for commands and one function for page events, as today. This rests on a command name and an event kind
  being two things. `each-command` refuses a handler key that names no declared command, before anything is read.

No recommendation is recorded.

### How the stop rule is passed, and what it accepts

`each-command` takes it by position, as a name, a tuple or array of names, or a function of the event. `each-event`
takes it as `:stop-on`, and it is one kind.

- By position in both, or named `:stop-on` in both.
- One name or kind in both, or a name, a list of names, or a function in both.

No recommendation is recorded. Not checked: how Janet treats a stop rule passed by position to a signature that takes
it by name. That decides whether an old `each-command` call is refused or read otherwise.

### What names an event, and under which key

A command event carries a keyword under `:name`. A page event carries a string under `:kind`.

- A keyword in both, or a string in both. UTERM-019 says `wait-for` takes the kind as a string "since an event's kind
  reaches Janet as one". `wait-for` and `:stop-on` already turn what they are given into a string, at lines 3065 and
  3098.
- One key in both, `:name` or `:kind`. A failure is a struct of `:kind` and `:message`, so `:kind` already has a
  second meaning in these helpers.
- Leave both as they are. This rests on a declared name and an event type being two things.

No recommendation is recorded.

### Whether a command reader takes `:on-drop`

The browser's readers pass a drop to `:on-drop`, and raise `:dropped` with no handler. The command readers only
raise.

- The command readers take `:on-drop` too.
- They only raise, as today.

No recommendation is recorded. The triage of 2026-12-29 lists this difference and does not call it a design call.

### Whether a `:stop-on` kind the program cannot see raises `:hidden-kind`

- `each-event` raises `:hidden-kind` at once, before it reads, as `wait-for` does. A script that passes such a kind
  and stops by `:stop` today would now fail.
- `each-event` goes on as today, and the doc sentence that promises the failure is withdrawn. A misspelled kind then
  runs to the deadline with no hint of the cause.

**Recommendation:** raise. The triage of 2026-12-30 in the scripting doc bug recommends it, since it matches
`wait-for` and the sibling-shape rule of the interface guidelines. Its critique upheld the report and found no user
answer, ADR, or Decision Log entry on the call.

Not checked: how the app fills the reader's `:kinds`.

### How an old script meets a changed function

The bug files do not list this as a design call. The triage of 2026-12-29 names the constraint under "Cost of a
change": an old script must be refused or read with its old meaning.

- A function whose meaning changes takes a new name, and the old name is refused by name as retired. This is the rule
  UTERM-063 states for a field or a message type.
- A function keeps its name where every old call fails by itself, such as on a missing argument, and takes a new name
  only where an old call would run with a new meaning.
- Every function keeps its name. An old script that relied on the raise from `wait-for`, or on the nil from
  `next-command`, would then act under a new meaning.

No recommendation is recorded.

## Risks

- **An old script acts under a new meaning** — likelihood: medium, impact: medium. A `wait-for` that returns nil lets
  a script carry on as if the event came. A `next-command` that raises stops the presenter at its first quiet poll.
  Mitigation: "How an old script meets a changed function" decides how an old call is refused, and the presenter
  example and `PresenterExampleTests` change in the same milestone as the helper.
- **Two renames and this change edit the same lines apart** — likelihood: medium, impact: low. The `pane-id` rename
  edits the event struct at line 2847, and the past-tense rename changes the kinds a script names. Mitigation: this
  proposal builds on both, and its docstrings and tests use the new keys and kinds.
- **A caller is missed** — likelihood: medium, impact: medium. The readers are called from package tests, UI tests, a
  shared UI test helper, the presenter, and the docs. Mitigation: the list under Milestones, and a search for each
  function name before a milestone is called done.
- **The shape is hard to change once scripts rely on it** — likelihood: low, impact: medium. Accepted: the scripting
  API is at version 0, and a later change lands in place under ADR-13 C1.

## Milestones

None yet. Every open question changes what is built, so milestones are written once they settle.

Whatever the shape, the work reaches these places. Each was checked on 2026-12-31 unless it says otherwise.

- The helpers and their docstrings in `uniterm_janet.c`.
- `docs/scripting.md`: "Reading the events" at lines 1057-1070, the page events sentence at lines 1299-1303, and the
  function table rows at lines 924-925.
- `examples/presenter/presenter.janet`, line 1098, and `PresenterExampleTests`.
- `ScriptCommandsJanetTests` and `ScriptBrowserJanetTests`, under `Packages/UnitermKit/Tests/ScriptRuntimeTests/`.
- Callers of `each-command`: `UITests/MenuBarUITests.swift`, line 371, `UITests/PaneTreeUITests.swift`, line 321,
  `UITests/UnitermUITestCase.swift`, line 514, and `DeclaredFileRunTests.swift`, line 917. `UnitermUITestCase` is a
  shared UI test helper, so a change there calls for the full UI suite.
- Callers of the browser's readers in `BrowserRemoteUITests`, `BrowserFullscreenUITests`, and `ScriptLintTests`.
- A test for a hidden `:stop-on` kind and one for `:stop-on "dialog-opened"`, beside the `each-event` cases in
  `ScriptBrowserJanetTests`. Each is written first and fails on the present code.

## Decision Log

- 2026-12-31: the two families of Janet event readers take one shape, and this proposal designs it. It carries the
  open calls of the event readers bug, the seven `await-` helpers, the hidden `:stop-on` kind, and the dialog event
  that never stops a loop.
- 2026-12-31: when `:stop-on` names `dialog-opened` and no `:on-dialog` is given, the loop's own handler gets the
  dialog event, and the loop then stops. With an `:on-dialog` handler, the kind is compared after that handler runs,
  and the loop stops. The open question listed two options, raising `:dialog` and stopping with `:stopped`. The bug
  file added the one chosen.

## References

- [The two Janet event readers are shaped differently](../bugs/20261224-the-two-janet-event-readers-are-shaped-differently.md)
- [The scripting doc says each-event raises where it returns](../bugs/20261228-the-scripting-doc-says-each-event-raises-where-it-returns.md)
- [each-event never stops on a dialog-opened event](../bugs/20261230-each-event-never-stops-on-a-dialog-opened-event.md)
- [ADR-17](../adr/ADR-17-interface-consistency.md): P3, one word and one handling for one thing in every interface
- [ADR-13](../adr/ADR-13-wire-compatibility.md): C1, a version 0 interface changes in place and never reinterprets
- [UTERM-019](UTERM-019-browser-automation.md): "Helper names", the browser readers as built
- [UTERM-024](UTERM-024-controller-input-channel.md): "Names", the command readers as built
- [UTERM-063](UTERM-063-outside-wires-stay-at-version-0.md): a changed meaning takes a new name
- `docs/interface-guidelines.md`, "Script and Program Interfaces"
