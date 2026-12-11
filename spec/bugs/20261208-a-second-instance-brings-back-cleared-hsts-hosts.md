# A second running instance brings back the HTTPS-only hosts another instance cleared

**Status:** fixed 2026-12-11
**Estimate:** large; non-trivial decisions, all already settled in UTERM-072 M1, so a standalone fix would duplicate it
**Validation:** confirmed by a package test with two stores on one file, which failed before the fix. The repro with
two running apps was not run.

## Observed

The user runs two instances of uniterm. In one, Clear Website Data reports "Cleared." The other instance later loads
an HTTPS page that sends a `Strict-Transport-Security` header. The file `Browser/hsts.json` then holds every host the
second instance knew before the clear. The first instance's own new hosts are gone from it too.

## Cause

`HSTSStore` reads the file once, in `init`. `persist()` in `Sources/BrowserModel/HSTSStore.swift` encodes the whole
list in memory and writes it over the file. It never reads the file again and takes no lock. The layout store keeps a
second instance from writing. The HSTS store has no such guard.

## Repro

1. Start two instances that share one Application Support folder. Visit an HTTPS host with an HSTS header in each.
2. In the first, choose Clear Website Data.
3. In the second, load another HTTPS host that sends the header.

Expected: `hsts.json` holds only the host from step 3. Actual, by the trace: it holds every host the second instance
recorded before the clear.

## Fix

A save reads the file again first, under a lock, and applies only its own changes. UTERM-072's "A save reads the file
again first" plans this, and its M1 checks cover it. That proposal is accepted, and its M1 is queued and not started. The lock must not make the main thread wait on another instance, per ADR-08.

## Triage notes

Traced 2026-12-10, not run. The run needs two live instances. The code matches the Cause section.

- `HSTSStore.load` runs only from `init(file:)`. `record` and `removeAll` both end in `persist()`.
- `persist()` encodes the in-memory `list` and writes it with `.atomic`. It never re-reads the file and takes no lock.
- The store is `@MainActor`, and `persist()` runs synchronously on the main thread.
- `removeAll()` returns a `Bool` that `BrowserWebsiteData` reads at line 103 to throw `hostsListKept`.
- UTERM-072 is now accepted and queued as M1. Its "A save reads the file again first" decision is the user's.

A fix in the current code cannot be small. It needs these pieces:

- A cross-process file lock.
- A save that moves off the main thread, per ADR-08.
- A record of this build's own changes since its last read, so the save applies a delta and not the whole list.
- A clear that awaits its own write, so `removeAll()` stops returning a plain `Bool`.

The settled decisions overlap M1's file format work: version 2, a list of entries, and kept entries. A standalone fix
would be rewritten by M1. The decisions here are not open, since the user settled them in UTERM-072. The open question
is only whether to fix this ahead of M1, and that is the user's call.

A package test could fail before the fix. It would build two `HSTSStore` values on one temp file. It would record a host
in store B, clear store A, then record another host in store B. It would assert the file holds only the last host.
Today the file holds both. This needs no UI test and no app launch.

## Fixed, 2026-12-11

UTERM-072 M1 fixed it. Each change to the list is saved off the main thread, one at a time in the order it was made,
under a lock beside the file. A save reads the file again under the lock and applies this build's changes to what the
file holds then. A change whose save failed is carried only while nobody else has written the file since. A clear
writes an empty file under the same lock, so a later save from another instance adds only its own new host.

`HSTSStoreKeptEntriesTests/testAClearInOneInstanceSurvivesALaterSaveFromAnother` builds two stores on one file, as the
triage notes sketched. It failed before the fix with the file holding both hosts, the one recorded before the clear
included. It passes now. `testAnEntryAnotherInstanceWroteSurvivesThisInstancesNextSave` covers the other direction.

Not run: the repro with two running apps.
