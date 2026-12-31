# A form question limited to one character says "Use at most 1 characters."

**Status:** open
**Observed:** 2026-12-30, by reading the code beside the text viewer's "1 lines" fix
**Validation:** read in the code. Not run in the app or in a test
**Purpose:** the message tells the person filling in a form what to change in an answer, per the `invalid` case of
`Verdict` in `Packages/UnitermKit/Sources/QuestionForm/FormChecker.swift`, lines 13-14: "The linear checks fail, with
the message to show."
**Reach:** a person who answers a `string`, `text`, `email`, or `url` question whose program set `maxLength` to 1, and
types two characters. `FormSpecReader.swift`, lines 476-479, takes `maxLength` for those four kinds. Two ASCII
characters are 2 bytes, under the byte cap of four bytes a character, so the answer reaches the length check.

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
