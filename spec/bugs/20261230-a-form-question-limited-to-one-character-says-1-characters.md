# A form question limited to one character says "Use at most 1 characters."

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Estimate:** small; no open design decisions
**Observed:** 2026-12-30, by reading the code beside the text viewer's "1 lines" fix
**Purpose:** the message tells the person filling in a form what to change in an answer, per the `invalid` case of
`Verdict` in `Packages/UnitermKit/Sources/QuestionForm/FormChecker.swift`, lines 13-14: "The linear checks fail, with
the message to show."
**Reach:** a person who answers a `string`, `text`, `email`, or `url` question whose program set `maxLength` to 1, and
types a longer entry. `FormSpecReader.swift`, lines 476-479, takes `maxLength` for those four kinds. For `string` and
`text`, two ASCII characters are 2 bytes, under the byte cap of four bytes a character, so the answer reaches the
length check. An `email` or `url` answer must pass its grammar first, so it takes a short valid one, such as `a@b` or
`a:b`.
The author of a program whose `default` is too long for a `maxLength` of 1 also reads the sentence, inside the spec
error "fails its own rules: ..." with the code `bad-argument`, which does not change.

## Observed

A question that allows one character answers a longer entry with "Use at most 1 characters."

## Cause

`string(_:_:)` in `Packages/UnitermKit/Sources/QuestionForm/FormChecker.swift` writes a fixed plural at lines 282 and
286:

- "Use at least \(minimum) characters."
- "Use at most \(maximum) characters."

Only the second can show for a limit of 1. An answer shorter than a `minLength` of 1 is empty, and `verdict(_:_:)`
answers an empty entry first, at line 28, with "This question needs an answer." or with no complaint.

## Repro

1. Have a program open a form with a `string` question whose `maxLength` is 1.
2. Type `ab` in the field.

Expected: "Use at most 1 character."

Actual, by the code: "Use at most 1 characters."

## Fix

Pick the noun by the limit, as the text viewer's status segment and the data viewer's counts do. Keep the first message
in step, so a later change to the empty-answer rule cannot bring "at least 1 characters" back.

No design call is known. No test was found that asserts either sentence for a limit of 1.

## Triage, 2026-12-31

Reproduced on the host with `swiftc`, by building `QuestionForm` and the modules under it, then calling
`FormChecker.verdict` on questions read by `FormSpecReader` with `maxLength` 1. `string` `ab`, `text` `ab`, `email`
`a@b`, and `url` `a:b` each gave "Use at most 1 characters." The app and the package tests were not run.

The noun is "character" for a limit of exactly 1, as `TextTab.counted` in `TextViewerApplet.swift` picks it. The fix
touches `FormChecker.swift`, with a regression test in `FormValidationTests.swift` for the maximum message. The minimum
message cannot show for a limit of 1, so no test can fail on it.

## Fix note, 2026-12-31

A limit of 1 now reads "Use at most 1 character." Other limits read as before, with the number written plain. Both
length messages in `FormChecker.swift` take the noun from one helper. `FormValidationTests.swift` pins the maximum
message for a limit of 1 and of 2 across the four kinds.
