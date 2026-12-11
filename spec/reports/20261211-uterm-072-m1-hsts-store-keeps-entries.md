# Work-queue run: UTERM-072 M1, the HSTS store keeps the entries it cannot read

Second row of the run that began 2026-12-11. The run state and the held row are in
[the first row's report](20261211-uterm-071-m1-m3-layout-file-keeps-what-it-cannot-read.md).

Row base: "Mark the layout file's unreadable windows and nodes work implemented".

## Plan for the row

One milestone. The HSTS file moves to a version 2 list of entries. Each entry is read alone through the scanner the
trust store uses, which moves to a target both stores share. Entries this build cannot read are kept as bytes. Saves
run off the main thread, under a lock, and read the file again first. A clear removes everything.

Check scope: `make fmt`, `make lint`, `make check`, and the full `make test-package`. UI class: `BrowserUITests`, which
drives Clear Website Data. The full package suite takes about 17 minutes on this machine.

## Best guesses from the plan

- The shared target is named `KeptFile`, and holds the scanner and the lock helper.
- The trusted-certificate test tries a test-only trust path and records the outcome. It never touches the keychain.

## Awaiting the user's ruling

Two pending overrides sit under decisions the user made on 2026-12-08. The user's text stands as written in both, and
`proposals.py check` reports each until the user answers.

- **"How builds without this reader share the file".** One bullet says a build from before this proposal fails its
  whole decode on a version 2 file that holds a kept entry with a short `\u` escape, starts empty, and overwrites the
  file. The accepted risk "A build from before this proposal overwrites a version 2 file" repeats it. On macOS 26, the
  deployment target, such a build reads only the version, sees a newer file, and leaves it untouched. A test pins
  that. Recommended: correct the bullet and the risk.
- **"What a newer version does".** It says a file at a newer version is left untouched. A newer file past the 4 MiB
  read bound whose `version` is not its first member is set aside instead. No build can write such a file, since
  every build writes `version` first, and a test pins that for this build. Recommended: accept the edge, or say that
  a writer puts `version` first.

## M1: the HSTS file keeps what it cannot read

Commit: "Keep the HSTS entries this build cannot read, and save beside other running builds".

The HSTS file is a version 2 list of entries, each naming its host. Each entry is read alone. One this build cannot
read is kept as its exact bytes and written back on every save, and so is a member it does not know. A version 1
file is read entry by entry and converted at the next save. A damaged one is copied aside first. A file that is not
JSON, has no usable version, or has a broken envelope is kept aside as `hsts.kept-N.json`, with a log line, and a
fresh list starts. A newer version is left untouched.

Saves and clears run on one serial queue, off the main thread, under the lock the trust store uses. Each save reads
the file again and applies only this instance's changes. A change whose save failed is carried to the next save. A
clear removes every entry, every kept copy, and a newer file, leaves an empty version 2 file, and reports success
only after its write. `PolicyFileScanner` and `LockedFile` moved to a new target, `KeptFile`, which both stores use.

Both HSTS bug files are closed: a second instance bringing back cleared hosts, and a file with no version being
overwritten. Each has a regression test that failed on the old store for the bug's own reason.

### The WebKit check

`BrowserHSTSUpgradeTests` records an HSTS header in a real web view, then loads the plain-HTTP address the offer
would start. WebKit upgraded the load to HTTPS. A control test shows the same load goes out over plain HTTP without
the header taking effect. WebKit ignores an HSTS header from a connection with a certificate error, so the test uses
WebKit's own private test switch for untrusted roots, on an in-memory data store. It lives in `BrowserInspectorTests`,
the one target allowed to call private WebKit. Nothing touches the keychain.

It does not prove the relaunch case. A probe with a persistent data store in a temp folder never wrote WebKit's HSTS
record to disk in 15 seconds, and a second store over the same folder sent the load unupgraded. So the first risk
keeps its impact of medium. The test also does not drive the applet's own offer button, and proves nothing about a
trusted root.

### Checks

- `make fmt`, `make lint`, `make check`: pass.
- `xcodebuild build-for-testing`: pass.
- `caffeinate -dimsu make test-package`, the full suite, after the last edit: pass, 7,010 tests, 16.9 minutes.
- **Not run: `BrowserUITests`.** The daemon guard exited 3, naming the same ten apps as in the first row's report.
- Crash folder: the implementer saw new `DocumentDecoderHelper`, `ListConverterHelper`, and `ImageDecoderHelper`
  SIGABRT reports during its runs, the same three that appeared before this work. No `xctest`, `testmanagerd`, or
  WebKit report.

Scope: the plan's list. Nothing widened.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- The read bound is 4 MiB. A larger file is kept aside, unless its version, read from its start, is newer. A save
  that would pass the bound writes nothing.
- A broken envelope is kept aside like a file that is not JSON: a repeated `version` or `list`, or a missing or
  mistyped `list` or `entries`. So is a version not written as plain digits above zero.
- Two readable entries for one host both stay readable, and a header replaces both.
- An entry is readable only when its host is in the form this build writes. A host with a control character, a
  space, or U+FFFD is not recorded.
- A change whose save failed is carried to later saves, newest per host. A clear drops the ones issued before it.
- A damaged version 1 file is not copied aside again when a kept copy already holds the same bytes.
- A file that cannot be moved aside stays, and the save writes nothing.
- The launch read stays on the main thread, bounded, with no lock. A move aside at launch runs later on the queue.
- A `max-age=0` for a host that only another instance wrote is lost. That host's offer stays hidden until its entry
  expires, which errs toward safety.
- `removeAll()` is now async, and `BrowserWebsiteData.clear` awaits it.

### Review

- Fixed, confirmed: a change whose save failed was lost at the next successful save. A test failed before the fix.
- Fixed: the notice for a bad version put the file's own bytes in the public log, which outlives a clear. The reason
  is fixed text now. A test failed before the fix.
- Fixed: a newer-version file past the read bound was moved aside, against the user's decision that a newer file is
  left untouched. A test failed before the fix.
- Fixed: a host with trailing dots was written readable and read back as kept. A test failed before the fix.
- Fixed: the scanner's move changed the trust store's message for policies that are not an array. The message names
  the value again, and a test pins it.
- Reverted: the run had lowered the first risk's impact to low. The evidence covers one session only, so it is
  medium again.
- Changed: the `\u` finding was logged as a correction of fact. The proposal is accepted, not frozen, so it is a
  pending override now.
- Added: tests for the copy-aside order, a save past the bound, and a file that cannot be moved aside.
- Removed: a duplicate test of a clear removing a newer file.
- ADR check: no conflict with an accepted ADR. Advisory, against the `proposed` ADR-18 P1: a file past the bound or
  with a broken envelope is set aside whole, so its readable hosts go unused. The proposal now lists it under ADR
  Deviations, with C1 cited for the ambiguous envelope and ADR-08's bounded read for the size.
- ADR candidates raised, not written, and none passes the bar for a new ADR: carrying unknown envelope members
  through, and the file-wide set-aside rules. Both would be amendments to ADR-18, which only the user changes.

### Left open

- `BrowserUITests`.
- Two probe folders the implementer could not delete, since the rm safety hook blocked it. They sit in the system
  temp folder, named `uniterm-hsts-probe-…`, and hold only fixture data.
- Checks with no test, by design: Settings shows nothing for the list, and the lock helper is shared, which is
  structural.

## Row review

Commit: "Carry a failed HSTS save only onto the file it read, and finish a failed clear the same way".

The row review read the milestone commit, whose last fix round no reviewer had seen. It confirmed four defects in
that round's logic for a save that failed. The milestone commit holds them. This commit removes them.

- A change that had already landed could be carried again after a later save failed. It then overwrote the file on
  every save.
- A carried change could land after another instance's clear, or over its newer header.
- A failed clear was not finished, so the next save brought the cleared hosts back.
- The carried set had no bound.

The carry was redesigned, and the redesign was reviewed twice before this commit. The rules now:

- A save that fails keeps its change with the state of the file it read: missing, or the file's device, inode, and
  modification time with its length and digest. A later save applies carried changes only when its own read finds
  that same state. Otherwise it drops them, so another writer's state wins. Every writer replaces the file by rename,
  so any write changes the identity, even one that leaves the same bytes.
- A change leaves the carried set when its save lands, and cannot return.
- A clear whose write failed is owed with the state it read. The next save finishes it only when the file is still in
  that state, and removes only the copies the clear meant to remove. When another writer came first, the owed clear
  is dropped. That call already reported failure.
- A save that cannot take the lock or read the file keeps what was carried.
- The carried set is capped at the list's 2,048 hosts. Past the cap it fails toward keeping a host HTTPS-only.
  Nothing is carried beside a newer file.
- A file past the read bound is left untouched only when its first member is a newer version. Everything else goes
  aside, version 0 and no version included, as the user decided. Every build writes `version` first.
- A clear reports success from that call's own results: its write landed and every copy was removed. The second
  review caught a clear that reported success after its write failed, and a test failed before that fix.

All carried state lives in one value that only the save queue touches.

### Best guesses

Each is in the proposal's "Row review fixes" Decision Log entry, dated 2026-12-11.

- A failed clear that another writer overtook is never finished later. The user was told it failed. The other choice
  was to finish it regardless, which writes over a newer build's file and over hosts another instance recorded.
- A save that cannot take the lock may drop its change when another instance wrote before that attempt. It errs
  toward the other instance, and the host returns at its next header.
- The writers' rule that `version` comes first.

### Also in this commit

- Amended in place: the run-decided decisions "What an entry this build cannot read does" and "Kept entries and the
  cap", and the risk "Keeping bytes grows the file". Each said less than the code does about files kept aside and
  the read bound.
- ADR Deviations, against the `proposed` ADR-18: every envelope fault that sets the file aside, under C1. A newer
  version leaving the readable list unused, under C1. A damaged version 1 entry copied aside and not written back,
  against P2, for the user's own conversion rule.
- Tests moved to the layer that owns the bookkeeping, `HSTSFile` and its pending state. Two slow store tests and a
  test-only accessor went.

### Checks

- `make fmt`, `make lint`, `make check`, `xcodebuild build-for-testing`: pass.
- `caffeinate -dimsu make test-package`, the full suite, after the last edit: pass, 1,019 s.
- Not run: `BrowserUITests`, as for the milestone.
- The last implementer could not list the crash report folder, since the permission check denied it. The run before
  it found no new report.

### Not tested

- A clear whose write lands while reading back the new file's identity fails. The same fix covers it, and no test
  can force that failure.
- The fallback claim that an older build's write gives a new inode rests on Apple's documentation of atomic writes.
