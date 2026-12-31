# A question form's handle is a number, where a handle is a string

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** `open-form` answers with "The form's handle" (`docs/scripting.md` line 912), which the script keeps and
passes to `wait-form` and `discard-form` (UTERM-022 "Lifecycle and results"). `docs/interface-guidelines.md` line 115
says a handle is a string.
**Reach:** every script that calls `uniterm/open-form` gets the number, and so does every reader of the JSON that
`uniterm ask form` prints (`ScriptAskRunTests.swift` line 329). `uniterm/ask` results carry it under `:form`. It
matters to an author who stores, builds, or types a handle. Passing it back unchanged works.
**Estimate:** large, since it changes a wire format, a script-facing value, and the JSON that `uniterm ask form`
prints; no open design decisions. The user's answer of 2026-12-31 settles the type and the new tags. See "Triage
2026-12-31".

## Observed

`open-form` answers `:form` as a whole number. `docs/scripting.md` calls it "The form's handle".

## Expected

`docs/interface-guidelines.md` says "A handle is a string. A caller keeps it and passes it back, and never reads meaning
into it."

## Who hits it

Authors of scripts that keep or build a handle. A script that passes the value back as it came works. No data is lost.

## Cause

`formAnswer(handle:placed:)` in `Packages/UnitermKit/Sources/ScriptHost/ScriptQuestions.swift` writes the number.

## Fix

Answer a string, and take a string back wherever a form is named. It changes a script-facing type, so the user confirms
it. Decide it with
[the two viewers' handles](20261224-a-handle-is-a-number-in-two-viewers-and-a-string-elsewhere.md), which break the same
line.

## Triage 2026-12-30

Still a bug. Shown by a trace and by existing tests, with no new VM run. `ScriptHost/ScriptQuestions.swift` line 306
puts `.integer(handle)` in the `open-form` answer, and `QuestionForm/FormAnswer.swift` line 55 does the same in each
result. `Tests/ScriptHostTests/Fixtures/forms.janet` line 16 asserts `(number? form)`, and
`ScriptHostAPITests.swift` line 387 runs it. The sweep's baseline package tests were green.

### Recorded decisions

Searched `spec/proposals/` and `spec/adr/`. No entry says which type a form's handle has. UTERM-022 says `open-form`
"replies with a handle" (line 253) and writes results as `{"form": <handle>, ...}`, with no type. The tests that
assert a number are `forms.janet` above, `ScriptFormTests.swift` line 112, and `ScriptAskRunTests.swift` line 329.
None is a user's decision.

### Relation to the viewers' handles

[The two viewers' handles](20261224-a-handle-is-a-number-in-two-viewers-and-a-string-elsewhere.md) broke the same
guideline line. It was fixed on 2026-12-30, without this one, by "Make a handle a string in the text and image
viewers". This is the case it left. That file records "Chosen 2026-12-24: a handle is a string in every applet". The
line cites no answer from the user, and who made it is not confirmed. A question form's handle comes from a host call
and not an applet command. The file's note "The user confirmed the change" names the two viewers only.

### The design call

Change the form's handle to a string, as recommended, or keep the number. A string meets the guideline and matches
every other handle. A script that does arithmetic on the value, or parses the printed `form` as a number, breaks.
Keeping the number leaves the written standard unmet.

### Fix, if confirmed

The other choices follow existing patterns:

- The spelling is `h<serial>`, as `AppletKit/HandleText.swift` writes it. `ScriptHost` does not depend on `AppletKit`,
  so it gains that dependency or `HandleText` moves to a module both reach.
- `wait-form` and `discard-form` carry the string on ScriptWire, as `read-capture` does. The protocol is at version 0
  and changes in place, under ADR-13 C1.
- A number passed to `wait-form` is refused and never reinterpreted, as the viewers do. The Janet check and its
  sentence follow `capture_handle`, "the handle must be a string". A string that names no form is `not-found`.

Files, under `Packages/UnitermKit/`:

- `Sources/ScriptHost/ScriptQuestions.swift`
- `Sources/QuestionForm/FormAnswer.swift`, and `FormSpecReader.swift` line 652, whose result budget measures the
  handle as a number and must measure the longest string
- `Sources/ScriptWire/ScriptProtocol.swift`
- `Sources/ScriptRuntime/ScriptAskOutput.swift` (its "not a number" message too), `ScriptAskCommand.swift`, and
  `ScriptSession.swift`
- `Sources/CJanet/uniterm_janet.c`
- `Package.swift`
- tests in `ScriptHostTests`, `ScriptRuntimeTests`, `ScriptWireTests`, and `QuestionFormTests`, and the `forms.janet`
  fixture

Outside the package, `App/QuestionsTestHook.swift` line 153 passes `form: 1`. `docs/scripting.md` needs no change
unless it is to name the type.

## Critique 2026-12-30

A second reading upheld the report, by reading the code. Nothing was run. The harm is small, since a handle passed back
unchanged works.

The reading of the user's confirmation holds. Line 88 of the viewers' bug file names the two viewers only, lines 101-102
leave forms as a bug of their own, and the commit that closed it names the viewers only. "Every applet", at line 53,
cites no answer from the user, and none was found under `spec/reports` or `spec/proposals`. ADR-17 P3 supports a string
and names no type.

The size is large, not medium. The fix changes a wire format, a public script value, and a command's JSON.

One part of "Fix, if confirmed" is wrong as written. `wait-form` and `discard-form` cannot change in place under call
tags 12 and 13. ScriptWire's own rule, at lines 17-20 of `ScriptWire/ScriptProtocol.swift` and lines 5-10 of
`ScriptRetired.swift`, gives a changed positional field a new tag and retires the old one. Retired call tag 3, at line
81 of `ScriptRetired.swift`, is the precedent. An old numeric body under tag 12 would be refused anyway for a realistic
serial, as an empty string and then trailing bytes. What a change in place loses is the refusal that names the tag as
retired. So the fix also touches `ScriptRetired.swift`, `ScriptCallTableTests.swift`, lines 22-23, and the constants at
lines 451-452 of `uniterm_janet.c`.

More that the list above leaves out, each with one answer:

- `QuestionForm` needs the spelling too, for its result and its budget. `Package.swift`, lines 403-406, says it has no
  AppKit, so it cannot depend on `AppletKit`. `HandleText` moves lower, or the string is passed in.
- The longest handle is about 11 bytes longer when encoded. A form within that margin of the reply cap becomes refused.
- `cfun_ask` and `discard_form_quietly` hold a `uint64_t`, near lines 2291 and 2329 of `uniterm_janet.c`.
- `WindowKitTests/QuestionsWireWindowTests.swift` matches `.integer`, and `ScriptLintTests.swift`, line 643, calls
  `(uniterm/wait-form 1)`.
- The UI class to run is `QuestionsWireUITests`.

## Decided 2026-12-31

The user answered on 2026-12-31: a question form's handle is a string, like every other handle. `open-form` answers a
handle such as `h12`, and a number is refused. `wait-form` and `discard-form` take new wire tags, and the old tags are
retired.

No design call is left open here.

## Triage 2026-12-31

Still reproduces. `ScriptHostAPITests.testFormCallsCarryTheSpecAndTheHandleAndRaiseStructuredErrors` passed in the VM,
and its fixture `forms.janet` asserts `(number? form)`.

No design decision is open. The type, the refusal of a number, and the new tags of `wait-form` and `discard-form` are
the user's answer under "Decided 2026-12-31". These follow from the code and its patterns:

- `open-form` keeps call tag 11. Its request does not change, and the handle is a named field of its reply, which an
  older reader refuses. "Let programs name places by identities they were given" changed replies the same way and kept
  tag 11. An older program built on ScriptWire would open its form and then fail on the answer.
- The spelling `h<serial>` keeps one owner. `HandleText` is in `AppletKit`, which neither `ScriptHost` nor
  `QuestionForm` reaches, so it moves to a module all three reach. `ScriptWire` serves if `AppletKit` gains it.
- The new calls carry the handle as text, at most `HandleText.maxBytes`. A string that names no form is `not-found`.
  A number is refused with "the handle must be a string", as `capture_handle` does.
- The result budget in `FormSpecReader.swift` measures the longest handle.

The files are those under "Fix, if confirmed", with the additions under "Critique 2026-12-30". The tests also include
`ScriptCodecTests.swift`, lines 81-84. `docs/scripting.md` may name the type.

## Critique 2026-12-31

A second reading of the code, the specs, and the history upheld the report. It ran nothing. It found no open design
call. The bug is held back from an unattended fix by its size alone, since it changes a wire format, a script value,
and the JSON that `uniterm ask form` prints.

Corrections to "Triage 2026-12-31".

- `open-form` keeps tag 11. The rule binds how uniterm reads an older program's message, and that request is
  unchanged. The commit that made this reply a record kept tag 11 too. What an older program sees: uniterm's own
  readers refuse the string. A separately built program that links ScriptWire would show its form and then fail, and
  its form ends when its connection does. No such caller is in the repo. Retiring 11 too would refuse it by name
  before a form shows. The user's answer names only `wait-form` and `discard-form`, so 11 stays, and the user is told
  in one line.
- `HandleText` does not move into `ScriptWire`. With that edge every applet would depend on the script wire for a
  small helper, and by `scripts/ci-select.py` every later `ScriptWire` change would run the smoke set in place of
  three applets' classes. Two shapes avoid the edge, and a caller sees no difference between them. A small target
  with no dependencies, as `PathNames` and `KeptFile` are, keeps one owner of the spelling and needs an entry in
  `scripts/ui-test-map.txt`. Or nothing moves: `FormSlots` keys its slots by the string, as `ResultStore` does at
  `AppletKit/ResultStore.swift`, line 200, and an unknown string then misses the lookup with no parsing.
- The cap on a handle is the wire's own, `ScriptCall.maxHandleBytes`, and the shim's
  `UNITERM_JANET_MAX_RESULT_HANDLE_BYTES`, as the capture calls use. It is not `HandleText.maxBytes`.
- The result budget measures the longest handle `FormSlots` can make, `h9007199254740991`, 17 bytes. The 32-byte cap
  would refuse forms that fit.
- The viewers' change is a precedent for the type, the spelling, `not-found` for an unknown string, and the refused
  number. For the positional wire and the shim the precedent is `read-capture` and `discard-capture`, and for the new
  tags it is retired call tag 3. The new calls take tags 29 and 30.

For whoever builds it.

- A test would go hollow. `forms.janet`, line 36, asserts that `(uniterm/wait-form "one")` fails. After the fix it
  still passes, but only because "one" names no form. It passes a number and checks for "the handle must be a
  string". Line 23, `(+ form 1000)`, becomes an unknown string, and lines 16 and 31 become `string?`.
- Files the list leaves out: `Tests/QuestionsAppletTests/FieldWidgetTests.swift`, line 44, which calls
  `scriptValue(form: 1, ...)`, and `scripts/ui-test-map.txt` if a target is added.
- The doc comment on `ScriptRetiredNames.current` describes each retirement in prose, and gains these two.
  `ScriptStrictDecodeTests` loops over the shipped table, so it covers the retired 12 and 13 with no change.
- Tests to add: a number refused by `wait-form` and by `discard-form`, `h01` as `not-found`, and a form at the exact
  edge of the result budget.
- `uniterm ask form` prints `"form":"h1"` where it printed `"form":1`. The command discards the handle right after it
  prints, and no `uniterm` subcommand takes one, so only a shell script that does arithmetic on the field breaks. The
  commit body names the change.

## Decided 2026-12-31, on the call tags

The user answered on 2026-12-31: `open-form` gets a new call tag too, and its old tag is retired with those of
`wait-form` and `discard-form`. An older program is then refused by name before any form shows. This replaces the
note in "Critique 2026-12-31" that `open-form` keeps tag 11. The three calls take tags 29, 30, and 31.

## Fix note 2026-12-31

`open-form` answers `:form` as a string such as `h1`, and `wait-form` and `discard-form` take that string. A number is
refused with "the handle must be a string", and a string that names no form is `not-found`. `uniterm ask form` prints
`"form":"h1"` where it printed `"form":1`. The three calls take call tags 29, 30, and 31. Tags 11, 12, and 13 are
retired, so an older program is refused by name before any form shows. `FormSlots` keys its slots by the string, and
`QuestionForm` owns the spelling, so no module gained a dependency.

Changed, under `Packages/UnitermKit/`:

- `Sources/QuestionForm/FormHandle.swift` (new), `FormAnswer.swift`, and `FormSpecReader.swift`
- `Sources/ScriptHost/ScriptQuestions.swift`
- `Sources/ScriptWire/ScriptProtocol.swift` and `ScriptRetired.swift`
- `Sources/ScriptRuntime/ScriptAskCommand.swift`, `ScriptAskOutput.swift`, and `ScriptSession.swift`
- `Sources/CJanet/uniterm_janet.c`
- tests in `QuestionFormTests`, `QuestionsAppletTests`, `ScriptHostTests`, `ScriptRuntimeTests`, `ScriptWireTests`, and
  `WindowKitTests`

Outside the package, `App/QuestionsTestHook.swift` and `docs/scripting.md`.
