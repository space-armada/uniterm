# An HSTS file with no version is overwritten, and version 0 reads as newer

**Status:** fixed 2026-12-11
**Validation:** confirmed by a package test that failed before the fix for both files
**Estimate:** large; covered by UTERM-072 M1, which is accepted and not started. A standalone fix has one non-trivial
decision, the kept-aside mechanism. See "Triage notes".

## Observed

A `Browser/hsts.json` with no `version` member starts an empty list, and the next recorded host overwrites the file. A
file at version 0 is treated as written by a newer build. It stays untouched, and the list is never saved.

## Cause

`HSTSStore.load` in `Sources/BrowserModel/HSTSStore.swift` decodes a `Header` first. A missing `version` throws, and
the `catch` returns an empty list with `isNewer` false, so `persist()` writes over the file. The guard
`header.version == currentVersion` sends every other number, lower ones included, down the newer-file path.

## Repro

1. Write `{"list":{"entries":{}}}` to `hsts.json`, start the app, and visit an HTTPS host that sends the header.
   Expected: the file is kept aside or left alone. Actual, by the trace: it is overwritten.
2. Write `{"version":0,"list":{"entries":{}}}`, start the app, and visit the same host. Expected: one stated behavior
   for an older file. Actual, by the trace: the log says the file stays untouched as newer, and nothing is saved.

## Fix

Keep both files aside and start a fresh list, as for a file that is not JSON. The user chose this on 2026-12-08, in
UTERM-072's "How builds without this reader share the file". UTERM-072 M1 carries the check.

## Triage notes

Traced again on 2026-12-10. `HSTSStore.load` in `Packages/UnitermKit/Sources/BrowserModel/HSTSStore.swift` still
decodes `Header` first. A missing `version` throws, and the `catch` returns `(HSTSList(), false)`. The next `persist()`
overwrites the file. A `version` of 0 fails `header.version == currentVersion` and returns `isNewer` true. Nothing was
run. No existing test covers either case. `HSTSStoreClearTests` covers only clears.

UTERM-072 is `accepted`, with M1 not started on the queue. It settles this bug's behavior: a file at version 0, or with
no version, is kept aside like a file that is not JSON, and a fresh list starts. M1 also lists "A `version` that is
negative, fractional, or not a number is kept aside like version 0". So the proposal covers the bug.

A fix ahead of M1 is not small. No aside mechanism exists today. A file that is not JSON is not kept aside either. A
standalone fix must pick the aside file's name, and what a second damaged file does to an earlier copy. M1 lists "A
damaged version 1 file met again does not pile up aside copies or lose an earlier copy's bytes". The proposal leaves
the name and the repeat rule open. The aside copy also holds host names, and UTERM-072 says Clear Website Data removes
it. That ties the fix to the clear. M1 rewrites `load`, `persist`, and the file format, so a standalone fix would be
rewritten at once.

Regression test sketch, for M1: a package test in `BrowserModelTests` writes `{"list":{"entries":{}}}` to a temporary
file. It builds `HSTSStore(file:)` and records a host. It asserts that the original bytes survive somewhere beside the
file. A second test does the same for `{"version":0,...}` and asserts that the store saves, not "stays untouched". Both
fail on today's code. The first fails because the file is overwritten with no copy. The second fails because nothing
is saved.

## Fixed, 2026-12-11

UTERM-072 M1 fixed it. A file with no version, at version 0, or with a version that is not a whole number above zero
is moved aside as `hsts.kept-N.json`, and a fresh list starts. The move runs on the store's queue, under the lock,
after a second read. A clear removes the copy.

`HSTSStoreKeptEntriesTests/testAFileAtVersion0OrWithNoVersionIsKeptAsideAndAFreshListStarts` failed before the fix for
both files. Neither was kept aside. The file with no version was overwritten by the next host, and the version 0 file
saved nothing. It passes now. `testAVersionThatIsNotAWholeNumberAboveZeroIsKeptAside` covers the other versions.
