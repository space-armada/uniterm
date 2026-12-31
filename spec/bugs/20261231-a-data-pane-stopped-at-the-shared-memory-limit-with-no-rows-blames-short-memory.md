# A data pane stopped at the limit on all open files with no rows says memory is in short supply

**Status:** open
**Observed:** 2026-12-31, by a reviewer of the notice for a load stopped at that limit, during a bug sweep
**Validation:** not confirmed. Traced in the code, and not run
**Purpose:** a load that reaches the limit on all open files together says so, and does not read as another cause, per
the doc comment at `Packages/UnitermKit/Tests/TableDataTests/TablePressureTests.swift`, line 149, and the user's
answer of 2026-12-31 in
`20261228-a-data-pane-does-not-say-that-the-open-files-together-reached-the-memory-limit.md`.
**Reach:** a user whose other data files hold the limit, and who opens an `.xlsx` whose shared strings pass the 32 MiB
floor. Traced. How often memory pressure stops the load first is not known.

## Observed

The pane and the history say "Loading stopped because memory is in short supply, so no rows are shown." The open files
together reached the limit, and memory is not short. The pane gives no advice to close other files.

## Cause

`SharedStringsHandler` in `WorkbookParts.swift` reserves for the strings before any row is read. The refusal goes
through `SpreadsheetLoad.swift`, line 143, and ends as a stop at the limit with no rows. `notices(of:)` in
`Packages/UnitermKit/Sources/DataViewerApplet/DataViewerApplet.swift` requires a row count above zero, so it skips its
whole switch, and the text at line 936 shows.

## Repro

Not run. Open enough large data files to hold half of physical memory in charged bytes, then open a workbook whose
shared strings are larger than 32 MiB. Expected: the pane says the open files together reached the memory limit.
Actual, by the trace: the sentence above.

## Fix

One design call: the words for a stop with no rows. The sibling bug's decided advice ends "to load more", which does
not fit when nothing loaded.

1. Choose the no-rows text by the stop's reason, in `body(of:)` and in `notices(of:)`, such as "Loading stopped because
   the open files together reached the memory limit, so no rows are shown. Close other data files, then open this file
   again to load it."
2. Leave it as it is.

The no-rows tests at `DataViewerAppletTests.swift`, line 424, and `DataAsideLoadTests.swift`, lines 401 and 448, look
for "memory is in short supply". The first uses a budget with no limit on all files, so it keeps that text.
