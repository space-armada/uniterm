# `wait-form` answers `:action` and `:outcome` as strings where `ask` answers keywords

**Status:** open
**Observed:** 2026-12-31, while the scripting doc's function rows were written from the code
**Validation:** traced in the code, not run
**Purpose:** a script reads a form's result the same way however it opened the form. `docs/interface-guidelines.md`
asks that one thing has one shape, and `spec/proposals/UTERM-022-questions-applet.md`, lines 137 to 141, gives
keywords for the result of `(uniterm/ask spec)`.
**Reach:** a script that opens a form with `open-form`, reads it with `wait-form`, and compares `:action` or
`:outcome` with a keyword, as it would for `ask`. The comparison is false and raises nothing.

## Observed

`cfun_ask` in `Packages/UnitermKit/Sources/CJanet/uniterm_janet.c` passes its result through `form_result`, which
turns `:action` and `:outcome` into keywords. `cfun_wait_form` returns the host's reply unchanged, so both are
strings. The `wait-form` docstring says only "returns the result as a struct". No test checks the Janet type that
`wait-form` answers. The row for `wait-form` in `docs/scripting.md` says "as strings", which describes the code.

## Fix

A design call, since UTERM-022 names keywords for `ask` alone.

- `wait-form` answers keywords, as `ask` does, and its doc row changes. A script that compares its values with
  strings breaks.
- `wait-form` keeps strings, and the doc row stands. Code moved from `ask` to `open-form` with `wait-form` stops
  matching, without an error.

## Decided 2026-12-31

The user answered on 2026-12-31: `wait-form` answers `:action` and `:outcome` as keywords, as `ask` does, and its
doc row changes to match. No design call is left open.
