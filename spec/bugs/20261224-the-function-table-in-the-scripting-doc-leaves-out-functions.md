# The function table in `docs/scripting.md` leaves out registered functions

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Estimate:** medium; one open design decision, the shape of the browser rows for helpers that are no command. See
"Triage, 2026-12-31".
**Observed:** 2026-12-24
**Purpose:** the table is where an author finds each function uniterm offers to a script, with what it takes and answers,
per `docs/interface-guidelines.md` line 122 and lines 105-107.
**Reach:** an author of a Janet program who reads `docs/scripting.md`, the reference for authors, and looks for a
function such as `read-clipboard` or `ask-confirm` in "The Functions" finds no row.

## Observed

Found by a survey of the interfaces uniterm offers to scripts and programs against ADR-17, principle P3. The ADR is
`spec/adr/ADR-17-interface-consistency.md`, and its status is accepted. P3 says one thing keeps one name and is
handled the same way throughout those interfaces.

`docs/scripting.md` has a table named "The Functions", on lines 770-803. The page's opening says the Janet functions
a program calls are there. The table leaves out twelve functions the `uniterm` module registers:

- `post-status`
- `read-clipboard` and `write-clipboard`
- `wait-form` and `discard-form`
- `ask`, `ask-confirm`, `ask-text`, `ask-choose`, `ask-number`, `ask-color`, and `ask-file`

A search of every file under `docs/` finds this much of them:

- `post-status` appears once, in `docs/scripting.md`, line 76, as an example of a call that names no target. The same
  line says "the clipboard calls" and names neither.
- `docs/scripting.md`, line 701, says "the `ask-*` functions" in the row of a table of turn budgets.
- `read-clipboard`, `write-clipboard`, `wait-form`, `discard-form`, and each of the seven `ask` names appear
  nowhere under `docs/`. Line 701 covers six of the seven by its pattern, and the plain `ask` function not at all.

No doc says what any of the twelve takes or answers. An author finds them only by reading the source.

## Cause

Paths are under `Packages/UnitermKit/Sources/`.

- `ScriptWire/ScriptCallTable.swift`, lines 58, 75-76, and 78-79: `post-status`, `read-clipboard`,
  `write-clipboard`, `wait-form`, and `discard-form` are among the names of the module's functions.
- `ScriptWire/ScriptCallTable.swift`, lines 193-199: the seven `ask` helpers are registered with the power each
  needs.
- `docs/scripting.md`, lines 770-803: the table has no row for any of them. Every other name on lines 58-84 of the
  call table has a row.

## Repro

Compare the names in `ScriptCallTable.swift` with the first column of the table.

Expected: a row for each function a script can call.

Actual: twelve functions have no row.

## Fix

Add a row for each of the twelve functions, with what it takes and what it answers. It needs no design call.

The scripting and driver interfaces are external wires at version 0. Under ADR-13, carve-out C1, a rename may land
in place, without a new version.

## Triage, 2026-12-29

Still a bug. A temporary package test compared `ScriptLint.moduleFunctions()` with the first column of the table, in
the VM. The module has 45 functions and the table has 32 rows. No row names a function that does not exist.

Thirteen functions have no row, not twelve. The list above misses `api-version`.

Some line numbers above are stale. The table is now on lines 878-913 of `docs/scripting.md`. The `ask-*` mention is on
line 821.

### Is it a bug?

Yes. `docs/interface-guidelines.md`, line 122, says "Every function uniterm offers has a row in the function table of
`docs/scripting.md`." ADR-17 P3, cited above, is about names and handling. It does not ask for a row.

An author who reads the docs cannot learn that `read-clipboard` or `write-clipboard` exists. The docstrings in
`uniterm_janet.c` do describe all thirteen, and `(doc uniterm/ask)` should show them. That was traced, not run. So
"only by reading the source" above overstates the harm. It does not make the table right.

### Fix

- Add thirteen rows to the table in `docs/scripting.md`, one per function.
- Add a package test in `ScriptRuntimeTests` that fails when a function of the `uniterm` module has no row, or a row
  names no function. It reads `ScriptLint.moduleFunctions()`, which is built from the arrays that register the module.
  The probe took 0.9 seconds. It cannot check what a row says a function takes or answers.
- The `ask` row takes a struct. `open-form` takes JSON text, so the two rows should not both say "A form".
- Write a form's handle as "a form's handle", with no type.
  [Its type is a bug of its own](20261228-a-question-forms-handle-is-a-number.md).

The `uniterm/browser` and `uniterm/canvas` helpers are outside this fix. The table lists the `uniterm` module.

## Critique on 2026-12-29

A second reader compared the names in the source and the doc, and ran nothing. The thirteen rows are safe to add. Leaving
the browser and canvas helpers out settles what a guideline means, so the user decides that part.

`docs/interface-guidelines.md` says "Every function uniterm offers has a row in the function table". Read as written, it
covers the 54 browser and 12 canvas helpers. Most have a row in a table of their own section:

| Helpers | In a section's table | Only in prose | Nowhere in `docs/` |
|---|---|---|---|
| Canvas, 12 | 12 | 0 | 0 |
| Browser, 54 | 44 | 9 | 1, `await-body` |

### Options

1. **Each module's functions have rows in that module's own table (recommended).** Add the thirteen rows and the ten
   missing browser rows, and say so in the guideline.
2. **Add only the thirteen rows now.** It is right under either reading. The ten browser helpers and the guideline's
   wording stay open.
3. **Put all 66 helpers in "The Functions".** It meets the sentence as written, and repeats 56 rows that can drift.

### For the build

- The test reads only the text between `## The Functions` and the next heading, and fails on a name with two rows. Its
  check that each row names a real function covers only names with no module prefix. Otherwise it would forbid option 3.
- The row for `open-form` changes from "A form", since it takes the form's JSON text and `ask` takes a struct.
- The line on "the `ask-*` functions" that spend a question turn misses plain `ask`, which spends one too.

## Triage, 2026-12-30

Still a bug, by a trace. Nothing was built or run. The table is now on lines 890-925 of `docs/scripting.md` and still has
32 rows. The thirteen functions named under "Triage, 2026-12-29" still have none. The `ask-*` mention is on line 823.

A search of `spec/adr/` and the Decision Logs under `spec/proposals/` found no entry on whether the browser and canvas
helpers need rows in "The Functions" or in a table of their own module. A search of the package tests found none that
reads the table. The rule on line 122 of `docs/interface-guidelines.md` came in the commit "Add script and program
interfaces to the interface guidelines", whose message does not say which modules the sentence covers. The open design
decision stands. The recommendation is option 1 under "Options".

## Critique 2026-12-30

A second reading upheld the report, by comparing the names in the source with the doc. Nothing was built or run.

The `uniterm` module registers 45 functions, in `uniterm_cfuns` and `helper_names`, from lines 2470 and 2751 of
`Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`. The table has 32 rows. The thirteen with no row are the twelve
listed above and `api-version`. No row names a function that does not exist. Eleven of the thirteen appear nowhere in
`docs/` or `README.md` as functions.

It found no recorded decision on the open call. `docs/scripting.md`, lines 5-6, says the functions in this table "are
in the `uniterm` module". That supports option 1 or option 2 over option 3, and does not settle it.

Option 1 forces two more choices, which the critique of 2026-12-29 did not raise:

- What a browser row looks like. The browser's tables are keyed by command, at lines 1285, 1310, and 1520 of
  `docs/scripting.md`. `wait-for`, `each-event`, and the seven `await-*` helpers are not commands. They need a table
  keyed by helper, or rows with no command.
- What the test guards. `ScriptLint.moduleFunctions()` covers the main module only. The browser's and the canvas's name
  arrays are `static` in C, at lines 2949 and 3634, with no accessor. A test of the main module alone leaves the
  rewritten guideline unguarded for 66 helpers. Guarding them takes a new accessor in C, which makes the fix a medium
  one. Without it, option 1 says that the gap stays.

The counts of 2026-12-29 hold: 54 browser helpers, of which 44 are in a table, 9 in prose, and `await-body` nowhere,
and 12 canvas helpers, all in a table.

The thirteen rows are right under every option. `ScriptRuntimeTests` already depends on `RepoFiles`, so a test of the
main module needs no change to the package.

## Decided 2026-12-31

The user answered on 2026-12-31: each module's helpers have rows in that module's own section, and a test checks all
three modules. The 13 rows are added to the main table, and the browser's 10 missing helpers get rows in the browser's
section. The test reaches the browser's and the canvas's names through a small new accessor in the C code.

Still open, and small: the shape of a browser row for a helper that is no command, such as `wait-for`.

## Triage, 2026-12-31

Still a bug, by a comparison of the name arrays in `uniterm_janet.c` with `docs/scripting.md`. Nothing was built or run.
The `uniterm` module has 45 functions and "The Functions", now at line 890, has 32 rows. The same thirteen have no row.
Of the 54 browser helpers, 44 are named in a `Helper` column of a table in "Browser" or "Browser Direct Methods", each
once. The ten with no row are `capabilities`, `wait-for`, `each-event`, and `await-result`, `await-bytes`, `await-find`,
`await-cookies`, `await-body`, `await-debug-result`, and `await-raw-result`. All 12 canvas helpers have rows.

The decision of 2026-12-31 settles which rows are added and what the test covers. It makes the fix medium:

- `docs/scripting.md`: the thirteen rows and the ten browser rows.
- `docs/interface-guidelines.md`: the rule on the function table says that each module's helpers have rows in that
  module's own section.
- `CJanet/uniterm_janet.c` and its header: an accessor for the browser's and the canvas's names, shaped like
  `uniterm_janet_module_function`.
- `ScriptRuntime/ScriptLint.swift` and a test in `ScriptRuntimeTests`: each name of the three modules has a row. The
  target already reads the doc, so the list in `scripts/test-ci.sh` does not change.

One design decision is open, the one the section above names. The ten are in no `Helper` column today, and nine of them
are no command. `capabilities` is a command too. The choices, ranked:

1. **A table keyed by helper in the browser's section (recommended).** Ten rows that say what each helper takes and
   answers, as "Canvas Diagrams" does. The command tables stay as they are.
2. **Rows in the command tables, with no command.** Each helper sits beside its commands. Those tables then hold rows
   that are not commands, and a helper such as `wait-for` has no one permission for the `Needs` column.
3. **One table of all 54 helpers.** It repeats 44 rows, which can drift.

## Critique 2026-12-31

A second reading upheld the report, and repeated the count of names against the doc's tables. It built and ran
nothing else. The one open decision stays open, the shape of the browser rows, with these corrections.

- The recommended table needs a `Needs` column. `docs/scripting.md`, line 1274, says "Each table below has a Needs
  column." A table copied from "Canvas Diagrams", with only `Helper` and `What it does`, makes that line false, and an
  author loses the permission each helper needs. The columns would be `Helper`, `Needs`, and `What it takes and
  answers`.
- The reason that holds against rows in the command tables is that those tables are keyed by command, and nine of the
  ten helpers are not commands. `wait-for` lacking one permission is no reason: the `next-events` and `read-result`
  rows already name several.
- `capabilities` is a command with a helper, and its section has no table. The question says that it goes in the same
  table.
- Where the table goes is part of the question. The browser's helpers sit under two top-level sections, "Browser" at
  line 1249 and "Browser Direct Methods" at line 1515. A subsection of "Browser" is the suggestion. The test reads
  both sections, and the reworded guideline does not imply a single browser section.

For whoever builds it.

- `ScriptLint.swift` may not need to change. The test target already depends on `CJanet` and `RepoFiles`, so the test
  can call the new accessor directly. A Swift wrapper that only a test calls is a test-only export.
- For the browser and the canvas, the test matches `(browser/<name>` and `(canvas/<name>` inside table rows only. A
  plain search of the text passes today for nine of the ten, because prose mentions them. For the main table it reads
  only the text between `## The Functions` and the next `##`.
- UTERM-093, a draft, may change the time limit, the stop rule, and the shape of `wait-for`, `each-event`, and the
  `await-` helpers, which are nine of the ten new rows. The rows describe today's code, so it does not block this.
- Beside this bug, in the same file: `docs/scripting.md`, line 1516, writes `(browser/capabilities)` with no argument.
  The helper requires a pane, as line 1280 shows and as `uniterm_janet.c` defines it. An author who copies it gets an
  arity error. The new `capabilities` row would contradict it, so this fix corrects it to
  `(browser/capabilities pane)`.

## Decided 2026-12-31, on the browser rows

The user answered on 2026-12-31: the helpers that are no command get one new table, keyed by helper, in a subsection
of "Browser". Its columns say what each helper needs, takes, and answers. `capabilities` goes in it too. The command
tables stay as they are. No design call is left open.

## Fixed 2026-12-31

`docs/scripting.md` has the thirteen rows in "The Functions": `api-version`, `post-status`, `read-clipboard`,
`write-clipboard`, `wait-form`, `discard-form`, and the seven `ask` functions. A new table under "Browser" holds
`capabilities`, `wait-for`, `each-event`, and the seven `await-` helpers.

`ScriptFunctionDocsTests` fails when a function of the `uniterm` module has no row in "The Functions", or a browser or
canvas helper is in no table of its module's sections. It also fails when such a table names a function the module does
not have. It reads the names from the C name arrays, through `uniterm_janet_module_function` and the new
`uniterm_janet_browser_function` and `uniterm_janet_canvas_function`. One of its tests imports `uniterm/browser` and
`uniterm/canvas` and fails when an array differs from what a script sees. No names differed on 2026-12-31.

The rule in `docs/interface-guidelines.md` now says that the `uniterm` module's functions have rows in "The Functions",
and each other module's in that module's own section.
