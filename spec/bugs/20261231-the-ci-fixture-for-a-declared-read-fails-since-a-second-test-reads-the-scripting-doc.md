# `make test-ci` fails on the fixture for a declared read, since a second test reads the scripting doc

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-31, in a bug sweep's baseline run of `make test-ci`
**Purpose:** `make test-ci` verifies CI's change detection with fixtures, per its help line in the `Makefile`. CI runs
it for a change to the selection's inputs, per "What CI runs" in `README.md`.
**Reach:** anyone who runs `make test-ci` on this branch, and CI's `checks` job. That job runs `make lint check
test-ci` on Linux for every change, per `.github/workflows/ci.yml`, and this case is in the Linux part.
**Estimate:** small; no open design decisions. One line of `scripts/test-ci.sh`. A trial on 2026-12-31 in a scratch
clone, with that line changed, ran `make test-ci` to exit status 0, so no later case fails.

## Observed

`make test-ci` stops at its first failure:

```text
FAIL: a declared read wins over the files known to reach no test: the selection does not satisfy
.package == ["ExecDriverTests","WindowKitTests"] and .ui == []: {"package_all": false, "package":
["ExecDriverTests", "ScriptRuntimeTests", "WindowKitTests"], "ui_all": false, "ui": [], "checks": []}
```

The 77 cases before it pass. The run stopped there, so it did not reach the later cases. With the expected list
corrected, a full run on 2026-12-31 passed every case, the later ones included.

## Cause

The case at `scripts/test-ci.sh`, lines 417-418, changes `docs/scripting.md` and expects the package targets
`ExecDriverTests` and `WindowKitTests`.

The commit "Say that each-event returns where wait-for raises, in the scripting doc" added
`Packages/UnitermKit/Tests/ScriptRuntimeTests/BrowserEventReaderDocsTests.swift`. Its line 11 reads
`RepoFile.file("docs/scripting.md")`. So a change to the doc now selects `ScriptRuntimeTests` too. The selection is
right, and the fixture's expected list is stale.

## Repro

```sh
PATH=/opt/homebrew/bin:$PATH make test-ci
```

Expected: every case passes. Actual: the failure above, and exit status 2.

## Fix

`scripts/test-ci.sh` now expects `ScriptRuntimeTests` in the list for a change to `docs/scripting.md`. The match stays
exact, so the case still fails when the selection takes in a target it should not. The selection itself is unchanged.
`make test-ci` then ran to its end with exit status 0, so no later case fails.
