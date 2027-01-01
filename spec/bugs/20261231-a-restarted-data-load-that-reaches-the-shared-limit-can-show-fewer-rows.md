# A restarted data load that reaches the limit on all open files can replace the table with fewer rows

**Status:** open
**Observed:** 2026-12-31, by a reviewer during a bug sweep
**Validation:** not confirmed. Traced in the code, and not run
**Purpose:** a restarted load never shows less than the pane did, per the contract on `restartLoad` in
`Packages/UnitermKit/Sources/TableData/TableSession.swift`: "so the pane never shows less than it did".
**Reach:** a user whose load was stopped by memory pressure, and whose other data files fill the limit on all open
files before the load restarts. Traced. Memory pressure and several large files are both normal use.

## Observed

By the trace, a table that showed N rows after a stop for memory pressure can show fewer than N once the load
restarts.

## Cause

Pressure stops a load with N rows. When the level returns to normal, `restartLoad` keeps the old lease charged. Other
files then fill the limit, and the new read stops below N rows. The guard against fewer rows, near
`TableSession.swift`, line 698, covers only a stop for low memory. A stop at the limit falls through to
`adoptRestart()`, and the smaller table replaces the larger one.

## Repro

Not run. A package test with a budget whose limit on all files is reached during the restart would show it.

## Fix

Not chosen. The plain fix extends the guard to a stop at the limit, so the earlier table stays. Whether the pane then
says anything about the restart that was dropped is for the fix to settle.
