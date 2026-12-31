# Some messages name a place `pane` and `window` where the rest say `pane-id` and `window-id`

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Estimate:** large, since it renames keys in the script interface and the driver wire, which are published interfaces.
No design call of this bug is open. "Decided 2026-12-31" settles the winning name, the losing name, what uniterm
sends, and that the four places change together. The `capture` frame changes with the capture wording bug, which still
has one open call: how the value `content` is retired. See "Triage 2026-12-31".
**Purpose:** one thing keeps one name in the interfaces scripts and drivers use, per `spec/adr/ADR-17-interface-consistency.md`
P3, lines 38-41, and `docs/interface-guidelines.md`, lines 113-114.
**Reach:** authors of Janet scripts that read a command event or call `open-file`, and authors of exec drivers that read an
`invocation` or send a `capture`, in normal use of those documented calls (`docs/scripting.md`, lines 306, 649, 720, and
1061).
**Observed:** 2026-12-24

## Observed

Found by a survey of the interfaces uniterm offers to scripts and programs against ADR-17, principle P3. The ADR is
`spec/adr/ADR-17-interface-consistency.md`, and its status is accepted. P3 says one thing keeps one name and is
handled the same way throughout those interfaces.

A reply names a place by `window-id`, `pane-id`, and `tab-id`. `docs/scripting.md`, lines 55-56, says the keys
`:window`, `:pane`, and `:tab` are retired, and that no reply carries them. Four other messages still use the short
names for the same identities:

- A command event that a Janet script reads carries `:pane` and `:window`.
- The driver's `invocation` frame carries `pane`. The `hello` frame on the same wire carries `pane-id`.
- The driver's `capture` frame takes `pane` and `tab`. The `command` frame on the same wire takes `pane-id` and
  `tab-id`, and refuses `pane` as retired.
- Janet's `open-file` takes `:pane`. A layout takes `:pane-id` and refuses `:pane`.

An author who reads `:pane-id` from a command event gets nil. A driver that reuses its command keys in a capture is
refused, and a wire error closes the channel. A script that passes `:pane-id` to `open-file` is refused too.

## Cause

Paths are under `Packages/UnitermKit/Sources/`, except those that start with `docs/`.

- `ScriptHost/ScriptCommands.swift`, lines 368-370: the reply of a read puts each event's pane under `pane` and its
  window under `window`.
- `CJanet/uniterm_janet.c`, line 2847: `fetch-commands` builds each event with `:pane` and `:window`. The
  `next-command` docstring on line 2861 shows the event as `{:name :next-slide :pane id :window window-id ...}`.
- `ExecDriver/ExecProtocol.swift`, line 305: the `hello` frame sends `pane-id`.
- `ExecDriver/ExecProtocol.swift`, lines 333-334: the `invocation` frame sends `pane`. `docs/scripting.md`, line 635,
  shows the frame that way.
- `ExecDriver/ExecProtocol.swift`, lines 401-403: the `command` frame knows `pane-id` and `tab-id`. Lines 105-109
  retire `pane` in a `command`, since it once named the pane by number.
- `ExecDriver/ExecProtocol.swift`, lines 476-493: the `capture` frame knows `id`, `pane`, `of`, and `tab`. Its
  refusal on lines 482-483 says to name the pane with `pane`, "the identity the app's hello and a find carry". The
  hello carries that identity as `pane-id`.
- `CJanet/uniterm_janet.c`, line 1318: `open-file` answers "the only option is :pane" to any other option.
  `docs/scripting.md`, lines 65 and 313, list the option as `:pane`.
- `WindowKit/LayoutRequest.swift`, lines 131-135: a layout that holds `pane` or `window` is refused as retired. The
  comment at `CJanet/uniterm_janet.c`, line 1683, and `docs/scripting.md`, line 285, name the key as `:pane-id`.

## Repro

In a Janet script that declared a command, read `(get event :pane-id)` from the event `next-command` returns.

Expected: the pane's identity, under the key every reply uses.

Actual: nil. The identity is under `:pane`.

From an exec driver, send `{"type":"capture","id":1,"pane-id":"p:...","of":"pane"}`.

Expected: the capture runs, since `pane-id` is the key a `command` frame takes.

Actual: the frame is refused with `the key "pane-id" in a "capture" message, which this uniterm does not know`.

## Is it a bug?

Yes. `docs/interface-guidelines.md`, lines 113-114, says a place is named `window-id`, `pane-id`, or `tab-id` in every
message, in both directions, and that `window`, `pane`, and `tab` are retired as keys for a place. ADR-17 P3 says one
thing keeps one name in these interfaces. Script and driver authors hit it in the shipped app.

The case for intent is that `docs/scripting.md` documents each short name as it is (lines 65, 254, 635, 704, 1049), and
that lines 55-56 retire the short keys only for replies. It does not hold. Those lines describe the code, and the
guideline covers every message in both directions.

Checked on 2026-12-29 with temporary package tests in the VM, since removed:

- Ran: `(event :pane-id)` is nil and `(event :pane)` holds the identity, against a fake host.
- Ran: `open-file` with `:pane-id` raises "the only option is :pane".
- Ran: the decoder refuses `pane-id` and `tab-id` in a `capture` frame as unknown keys.
- Ran: the existing test that pins `pane` in the `invocation` frame passes.
- Traced only: the `hello`, `command`, and layout sides, and that a refused frame ends the driver.

## Fix

No fix has been chosen. It needs these design calls:

- Which name wins. The options are `pane-id`, `window-id`, and `tab-id` everywhere, as replies use, or the short
  names everywhere. The second option reverses the retirement that `docs/scripting.md` records.
- What happens to the losing name in each message. The options are to refuse it by name as retired, as the
  `command` frame and a layout do today, or to refuse it as unknown.
- Whether the four places change together or one at a time.

The scripting and driver interfaces are external wires at version 0. Under ADR-13, carve-out C1, a rename may land
in place, without a new version.

## Chosen fix

Chosen 2026-12-24: every message uses `pane-id`, `window-id`, and `tab-id`. This is the first call's first option, the
names replies use.

Command events, the driver's `invocation` and `capture` frames, and `open-file` change to match.

The other two design calls are not settled here: what happens to the short name in each message, and whether the places
change together.

Recommended for those two on 2026-12-29, not yet confirmed:

- Refuse a short name a caller sends as retired, by name: `pane` and `tab` in a `capture` frame, and `:pane` in
  `open-file`. `ExecRetired` in `ExecDriver/ExecProtocol.swift` states this rule for the exec wire, and a layout does
  the same. A message uniterm sends carries only the long key, so a script that reads `:pane` from an event gets nil.
- Change the four places together.

[20261224-capture-uses-different-words-in-janet-and-on-the-driver-wire](20261224-capture-uses-different-words-in-janet-and-on-the-driver-wire.md)
changes the same `capture` frame.

## Triage 2026-12-30

Traced against the current code. All four places still use the short names. Nothing was built or run.

The "Chosen fix" above is recorded and cites no answer from the user. Who made it is not confirmed.

Earlier proposal entries record the short names. None of them is credited to the user. A fix that renames would amend
them.

- Command events: `spec/proposals/UTERM-026-screen-control.md`, lines 347-348, under an autonomous decision, keeps
  `:pane` and adds `:window`, so that scripts that read `:pane` keep working.
- `invocation`: `spec/proposals/UTERM-028-exec-driver-commands.md`, lines 236-237, under an autonomous decision, sends
  `pane`.
- `capture`: `spec/proposals/UTERM-055-exec-drivers-capture-panes.md`, line 199 (autonomous) and lines 503-504 (run
  best guess), say the key stays `pane`.
- `open-file`: `spec/proposals/UTERM-018-open-in-nearest-capable-pane.md`, lines 738-739, records `:pane` in an As
  built note, which is not a decision.
- The losing name: `spec/proposals/UTERM-064-programs-name-what-they-act-on.md`, lines 236-240 (autonomous), refuses
  the old numeric `pane` and `window` keys by name in JSON bodies. It does not speak to these four places.
- Whether the four change together: no entry found.

Tests that assert the present names, under `Packages/UnitermKit/Tests/`:

- `ScriptHostTests/ScriptCommandEventTests.swift`, line 259, and `ScriptHostTests/DeclaredFileRunTests.swift`, line 918.
- `ExecDriverTests/ExecCommandFramesTests.swift`, line 199.
- `ExecDriverTests/ExecCaptureFramesTests.swift`, lines 35-41.
- `ScriptHostTests/Fixtures/open-file.janet` and `bad-open-file.janet`.

The `docs/scripting.md` line numbers above have since moved. Lines 254, 285, 635, 704, and 1049 are now 264, 295, 649,
720, and 1061.

## Critique 2026-12-30

A second reading upheld the report. It corrects two lines of the triage above, and adds a decision.

The triage says UTERM-064 does not speak to these four places. It does, for one of them. Lines 238-240 of
`spec/proposals/UTERM-064-programs-name-what-they-act-on.md` name the exec capture frames: an identity there goes under
a new key, and the numeric `pane` key is refused by name. UTERM-055, lines 503-504, later kept `pane`, as a run best
guess. So for `capture`, what happens to the losing name is largely recorded, as an autonomous entry.

The triage leaves out `spec/proposals/UTERM-063-outside-wires-stay-at-version-0.md`, lines 163-170, also autonomous.
Each wire keeps a table of retired names, and a test sends each one. That supports `pane` and `tab` of `capture` going
into `ExecRetired`. It does not cover `open-file`, whose option the Janet shim checks.

The added decision is about the messages uniterm sends. After the rename, a script that reads `(event :pane)` gets nil,
and a driver that reads `pane` from an `invocation` gets nothing. No refusal can catch either, since uniterm is the
sender. The options are a clean switch, or sending both keys for a time. The recommendation of 2026-12-29 above assumes
the clean switch without asking. Sending both keeps a retired key in use.

`docs/scripting.md`, lines 55-56, retires the short keys for replies only. Lines 65, 649, 716, and 1061 document the
short names.

More places a fix touches:

- `uniterm_janet.c`, line 2695: the docstring of `read-command-events` shows `:pane` and leaves out `:window`. The
  docstring of `open-file` is at lines 2562-2566.
- `docs/scripting.md`, lines 65, 306, 323-331, and 908.
- `ScriptRuntimeTests/ScriptCommandsJanetTests.swift`, lines 132 and 286. Line 286 asserts `(nil? (chosen :pane))`. It
  would pass after the rename and prove nothing.
- `WindowKitTests/ExecDriverCaptureTests.swift`, lines 106 and 443-602.
- `WindowKitTests/ExecDriverTrustTests.swift`, lines 690 and 719.
- `ExecTestSupport/Fixtures/driver.pl`, lines 491 and 495.
- `UITests/ScriptRunUITests.swift`, line 187.

Not checked: whether `driver.pl` reads the invocation's `pane`.

## Decided 2026-12-31

The user answered on 2026-12-31: every message names a place as `pane-id`, `window-id`, and `tab-id`, and the four
places change together. A short name that a caller sends is refused by name. uniterm sends the long name only, so a
script that reads `:pane` gets nil until it is updated.

No design call is left open here. The `capture` frame changes with
[the capture wording bug](20261224-capture-uses-different-words-in-janet-and-on-the-driver-wire.md).

## Triage 2026-12-31

Still reproduces. The four places read as "Cause" says. Ran in the VM: `ScriptCommandEventTests`,
`ScriptCommandsJanetTests`, `ExecCommandFramesTests`, and `ExecCaptureFramesTests`, 51 tests with no failures. Some of
them assert the short names, so their passing shows the names are unchanged. `open-file` was traced only, at
`CJanet/uniterm_janet.c`, line 1318.

What remains is how to build the decision, and each point follows an existing rule or pattern:

- `pane` and `tab` of `capture` join `ExecRetired` in `ExecDriver/ExecProtocol.swift`, so the refusal names them.
- `open-file` with `:pane` is refused in the shim with a message that names `:pane-id`, as a layout refuses `:pane`.
- The proposal entries that record the short names, listed under "Triage 2026-12-30", are amended with the decision.

`driver.pl` does read the invocation's `pane`, at lines 188-189, which "Critique 2026-12-30" left unchecked. It also
writes and rewrites the capture keys at lines 148-152 and 491-496.

Replies and events from applets with tabs are not a fifth place. The applets name the tab as `tab`, and
`referencingPlaces` in `WindowKit/MainWindowController+Find.swift` replaces it with the three long keys before a program
reads it.

## Critique 2026-12-31

A second reading of the code and the specs upheld the report. It ran no test. It found no open design call. The bug is
held back from an unattended fix only by its size: it changes a script interface and a wire across the script host, the
C shim, and the exec driver. The work is mechanical, with no migration, and `ExecProtocol.version` stays 0.

Corrections to "Triage 2026-12-31".

- The four proposals are `implemented`, so their text is frozen and is not rewritten. Each takes the marker "Changed
  by the user on 2026-12-31; see Decision Log." and a Decision Log entry of that date that says "Changed by the user".
  The places are UTERM-026, the decision at line 347; UTERM-028, the decision at line 236; and UTERM-055, "The frames'
  fields" at line 199, with its milestone checks at lines 333 and 361. UTERM-018, lines 738-739, is an As built note
  that was true of what shipped, so its text stays.
- `open-file` follows the shim's own pattern for a retired key, at `CJanet/uniterm_janet.c`, lines 1160-1164, not a
  layout's refusal, which is in Swift.
- The rename of `pane` and `tab` in `capture` does not wait on how the value `content` is retired. They are separate
  keys. That call belongs to `20261224-capture-uses-different-words-in-janet-and-on-the-driver-wire.md`.

Files and lines the lists above leave out.

- `WindowKit/MainWindowController+DriverCapture.swift`, lines 108, 118, and 304: its errors tell a driver's author to
  use `tab` and `pane`. A driver that follows them after the rename is refused and ended. The refusal at
  `ExecDriver/ExecProtocol.swift`, lines 482-484, and the field names at lines 491-493 change with them.
- `ScriptRuntimeTests/ScriptCommandsJanetTests.swift`, lines 286-287: both checks pass and prove nothing after the
  rename, so both move to the long keys. Line 68 is the fake host's event.
- `ScriptRuntimeTests/PresenterExampleTests.swift`, lines 90 and 104, build events with `"pane"`.
- `ScriptHostTests/ScriptCommandEventTests.swift`, line 617, and `ExecDriverTests/ExecCaptureFramesTests.swift`,
  lines 55 and 76-79.
- `docs/scripting.md`, lines 264 and 1065.
- `ExecTestSupport/Fixtures/driver.pl`, lines 147-153, becomes redundant and is deleted, not renamed.

Tests to add: `open-file` with `:pane` is refused with text that names `:pane-id`; a command event and an `invocation`
each carry the long key and lack the short one. The shipped examples read neither short key and need no change.

## Decided 2026-12-31, to build

The user answered on 2026-12-31: build the rename now. No design call is open. "Critique 2026-12-31" lists the
corrections the build follows.

## Fix, 2026-12-31

Built as "Decided 2026-12-31" and "Critique 2026-12-31" say, together with the capture wording bug. The protocol
versions stay 0.

A script's command event carries `:pane-id` and `:window-id`. A driver's `invocation` carries `pane-id`, and its
`capture` takes `pane-id` and `tab-id`. Janet's `open-file` takes `:pane-id`. A script that passes `:pane` is told to
write `:pane-id`. A driver that sends `pane` or `tab` in a `capture` is ended, and the error names the new key. A script
or driver that reads the old key from uniterm gets nothing until it is updated.

Changed under `Packages/UnitermKit/Sources/`: `CJanet/uniterm_janet.c`, `ScriptHost/ScriptCommands.swift`,
`ExecDriver/ExecProtocol.swift`, and `WindowKit/MainWindowController+DriverCapture.swift`. Also `docs/scripting.md`,
`docs/interface-guidelines.md`, and Decision Log entries in UTERM-026, UTERM-028, and UTERM-055.
