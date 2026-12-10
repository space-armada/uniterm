# An `ev/` wait at the top of a file loaded by Janet's `import` still returns at once

**Status:** open
**Estimate:** medium; one file plus its test. The one decision, fail or allow, is trivial. Fail wins.
**Observed:** 2026-12-07, while fixing `20261206-ev-sleep-returns-at-once-in-scripts.md`
**Validation:** reported by the fix's implementer from the code. Not reproduced. The 2026-12-10 triage traced the code and ran nothing. No `janet` binary is installed, and a triage run adds no test.

## Observed

The host now runs Janet's event loop after each top-level form of a script, a package entry, and a REPL entry. A module
that a package loads through the host's own loader fails its import by name when it waits while it loads. A plain file
loaded through Janet's own `import` takes neither path. A top-level `(ev/sleep 1)` in such a file still returns at once,
and the rest of that form is dropped with no error, as before the fix.

## Fix

Either fail the import the same way the host's package loader does, with a message that names the file and says to
call `ev/` functions from a function, or refuse to let Janet's own loader run when the host's loader applies. Check
first whether a script can reach Janet's file `import` at all under the default sandbox, which denies file reads.

## Triage notes (2026-12-10)

Reachable. `install_package_loader` runs only when a package is given (`run_entry` in
`Packages/UnitermKit/Sources/CJanet/uniterm_janet.c`, near line 4359). A plain script keeps Janet's own module paths and
loaders. The default sandbox denies file reads, so `import ./mod` fails there. `--allow fs-read` is grantable, and then
the import loads the file through Janet's own source loader.

Fail or allow. Failing is the complete option. The package loader already fails a wait by name
(`cfun_package_load`, near line 4185), and its test comment says a module must not wait. Allowing leaves the dropped
form with no error, which is the reported bug. Failing is trivial.

Mechanism. Janet's source loader cannot tell the host that a form waited. The fix replaces the `:source` loader, when a
script holds fs-read, with a host function. It shares the parse and compile loop of `cfun_package_load`, and reads the
file in place of a package source. Native and image loaders stay denied by the default sandbox. Check first that path
resolution and `module/cache` still behave as Janet's loader does for `./` and `JANET_PATH` imports.

Regression test. A `ScriptRuntimeTests` case runs `(import ./mod)` with fs-read granted. `mod.janet` holds
`(ev/sleep 0.1) (print "after")`. The test expects the import to fail with a message naming the file. It fails today
because the import returns, with no error.

## Repro

Write `mod.janet` holding `(ev/sleep 1) (print "after")` beside a script that runs `(import ./mod)`, with file reads
allowed. The import returns with no pause.
