# A nested table that stops loading early with rows posts no notice about it

**Status:** open
**Observed:** 2026-12-31, by a reviewer during a bug sweep
**Validation:** not confirmed. Read in the code, and not run
**Purpose:** a load that stops early keeps its rows and says so in a notice, per
`spec/proposals/UTERM-062-viewer-tabs.md`, line 601.
**Reach:** unproven; a user who opens a nested value large enough to stop at a budget or under memory pressure. No
such nested value is known.

## Observed

By the code, `NestedTable.notices()` covers only a skipped sort and cut rows. A nested table that stops at its own
budget, at the limit on all open files, or under memory pressure shows the rows it has and no notice that more exist.

## Cause

`NestedTable.notices()` in the data viewer has no case for a stopped load.

## Repro

Not run.

## Fix

Not chosen. The nested table would post the notices the main table posts for the same stops. Where a popover shows
them is a design call.
