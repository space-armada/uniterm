# A question form's handle is a number, where a handle is a string

**Status:** open
**Purpose:** `open-form` answers with "The form's handle" (`docs/scripting.md` line 912), which the script keeps and
passes to `wait-form` and `discard-form` (UTERM-022 "Lifecycle and results"). `docs/interface-guidelines.md` line 115
says a handle is a string.
**Reach:** every script that calls `uniterm/open-form` gets the number, and so does every reader of the JSON that
`uniterm ask form` prints (`ScriptAskRunTests.swift` line 329). `uniterm/ask` results carry it under `:form`. It
matters to an author who stores, builds, or types a handle. Passing it back unchanged works.
**Estimate:** medium; one design call the file names, the change of a script-facing type, which no user answer for
forms settles.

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
