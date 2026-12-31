# A question form's handle is a number, where a handle is a string

**Status:** accepted 2026-12-31. The fix is chosen under "Decided 2026-12-31" and is not built.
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
