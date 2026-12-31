# UTERM-096: Compare Names as Their Volume Does

**Status:** draft
**Created:** 2026-12-31
**Updated:** 2026-12-31

## Dependencies

- No proposal.

## Impacts

- UTERM-015 — line 695 says a scope and a path compare "as APFS does". UTERM-015 is implemented, so its text is
  frozen. "What becomes of the text and tests that say the two forms are one" below decides whether it takes a
  "Superseded in part" marker.
- UTERM-092 "How names are compared after the split" — it keeps a composed and a decomposed spelling equal, and
  `PathRelativePartTests.swift` asserts it for `.exact`. UTERM-092 is implemented. Every candidate under "How an exact
  comparison treats the two forms" that compares bytes reverses it for some caller.
- `docs/saved-state.md` — "Whether one saved approval may hold both forms" and "What an approval saved in the other
  form does" change what a saved approval means.
- `docs/scripting.md`, "Remembered Folders and Links" at line 970, and the skip folders sentence at line 541.

## ADR Deviations

- None known while the questions are open. The bug file says that opening another file than the one named breaks
  ADR-19 P1, and that ADR-19 does not say when two names count as the same. An answer that keeps two forms equal on a
  volume that holds both would need an entry here.

## Summary

A name such as `café` can be written with one character for the `é`, or with an `e` and a combining accent. APFS
treats both spellings as one name. A volume that compares bytes can hold both as two files. uniterm treats them as one
on every volume, so an approval for one folder can cover the other, and an open can reach another file than the one
named.

This proposal designs how uniterm compares two names that differ only in Unicode form. It covers approvals to read,
the scoped open, launch grants, the maps of resolved folders, and the image viewer's listings.

## Motivation

The bug is
[names that differ only in Unicode form count as one](../bugs/20261224-names-that-differ-only-in-unicode-form-count-as-one.md).
It carries checks of 2026-12-28 and 2026-12-31, a triage of 2026-12-30, and a critique of 2026-12-31.

### What goes wrong

On a volume that holds both forms of one folder name:

- A program approved to read one folder asks for the other. The request counts as covered, so no question is asked.
- An open inside the second folder is looked up in the first, so a file other than the one named opens.
- `ReadAccess.mayShow` tells a controller the title and directory of a pane whose file is in the other folder.
- "Allow in this pane" for one program or folder also covers a launch that names the other.
- The image viewer lists only one of two such images, or moves the selection from one to the other.

### Why it is a bug

The first line of `PathComparison`'s doc comment says two names are told equal "as the volume holding them tells
them". `testCaseAndNormalizationFollowTheVolume` in `ScopedLookupOpenRefusalTests.swift` says a file in another
normalization opens "exactly when the volume says the names are equal". `docs/scripting.md`, under "Remembered Folders
and Links", says names compare by the folder's own volume rule. The code already asks each volume for its case rule.

On APFS the present behavior is right. UTERM-015 and the `ReadScope` header say scopes compare "as APFS does".

### The cause

- `key(_:)` in `Packages/UnitermKit/Sources/SourceAccess/PathComparison.swift` always normalizes, even for `.exact`.
  `isCovered(by:)` in `ReadScope.swift` and the root lookup in `ScopedOpen.swift` compare through it.
- The maps of resolved folders are keyed by `String`. They are in `ReadScope.swift`, `ScriptHost/ScriptConsent.swift`,
  and `ScriptHost/ScriptHost.swift`. Two runs that name the two forms share one answer.
- `Grant.covers` in `WindowKit/ExecLaunchAuthority.swift` compares the program and the folder with `==`.
- `ImageViewerModel/ImageListing.swift`, `FolderListing.swift` beside it, and
  `ImageViewerApplet/ImageViewerApplet+Prefetch.swift` compare names with `==` and a `Set<String>`.
- The image viewer's `FitCache.swift` matches by name and modification time. Two such images with one time can show
  each other's cached picture.

### What was run

- 2026-12-28: a temporary package test in the VM, with path strings and no volume. A scope for the composed folder
  covered a scope for the decomposed one, contained a path in it, and let `ReadAccess.mayShow` disclose a source in
  it. `ScopedOpen.start` put a request for the decomposed folder into the composed root's resolved path. A scope could
  not list both forms. Two images that arrived in separate scan batches were listed as one.
- 2026-12-28: ExFAT, UDF, MS-DOS, case-sensitive HFS+, and case-sensitive APFS disk images each refused the second
  name.
- 2026-12-31: a small NFSv3 server on the Mac, comparing names by bytes, served `café/inside.txt` under both forms.
  macOS 27.0 mounted it with `mount_nfs` and no `nfc` option. The mount listed both folders, with two inode numbers,
  and each read its own content. `PathComparison.swift` and `PathNames.swift` from the tree, compiled into a small
  program, read the two folders as different and still reported a file in the decomposed one as inside the composed
  one.

Traced, not run: the approval panel, the walk that opens the file, the launch grant, and the maps of resolved folders.
Nothing was run in the app.

### Who meets it

A person whose NFS share holds both forms of one folder name, and who approves a program to read one of them, allows a
launch in a pane for one, or opens its images. A scope must name a folder inside `/Volumes` or `/Network` to reach a
share mounted there.

What is not shown:

- How a real share comes to hold both forms. The NFS check used a hand-written server. A likely producer is a Linux
  user and a Mac program that each create the same name on one export. A real Linux export would settle it.
- Whether macOS's SMB client keeps the two forms apart.

### What a smaller fix leaves

Comparing launch grants and listed image names by their UTF-8 bytes, as the File Explorer does, needs none of the
decisions below. Built alone, it would leave the approval leak and the wrong-file open in place.

## Design Decisions (Settled)

### A proposal carries the bug

This proposal carries the bug. It holds the bug's open points as questions, starting with the check of what the system
returns for each spelling.

**Decided by:** user, 2026-12-31

## Design Decisions (Open)

The first item is a check, not a choice. The questions after it depend on its result, and none is answered here. No
recommendation is recorded for any of them.

Two constraints bear on several questions:

- The SDK's `sys/attr.h`, `sys/unistd.h`, and `sys/mount.h` name no query for whether a volume tells the two forms
  apart.
- One place keeps the two forms equal on purpose. `docs/scripting.md`, line 541, says a controller package's skip
  folders treat a decomposed spelling as the composed one on every volume, so that the signer, the reader, and the
  copy agree.

### What the system returns for each spelling

This check comes first. The lookup helper returns a name as the volume stores it, through `F_GETPATH`, at
`LookupServing/LookupOperations.swift`, lines 329-336. What that call returns for each spelling has not been checked
on APFS or on NFS.

- Both spellings on APFS resolve to one stored name, and on NFS each resolves to its own. Comparing resolved real
  paths by bytes is then right on every volume, and nothing has to ask a volume which forms it keeps apart.
- The call returns the spelling the caller gave, on either volume. Resolved paths then tell nothing, and that
  candidate drops out of the next question.

Every question below depends on this result. "How uniterm learns which volumes keep the two forms apart" may fall away
with it.

### How an exact comparison treats the two forms

An approval on APFS may be written in either form.

- Normalize only where the volume is known to treat the two forms as one, and compare bytes where that is not known.
  It never widens a scope on a share, and an approval on APFS keeps covering both spellings.
- Compare bytes everywhere. It never widens a scope, and an approval on APFS written in the other form asks again.
- Compare resolved real paths by bytes. It holds only if the check above shows one stored name for both spellings on
  APFS.
- Keep the behavior. An approval can then cover a folder the user did not see.

### How uniterm learns which volumes keep the two forms apart

This applies only where the answer above normalizes on some volumes.

- Go by the file system type from `statfs`. Untried.
- Check whether both spellings open the same file. Untried. It looks at a name the user may not have approved, which
  UTERM-015's As built text rules out for the scoped open.
- Have the lookup helper report it as a second fact. That changes the helper's wire.

### What an approval saved in the other form does

An approval saved on APFS may name a folder in the form the user did not type later.

- It keeps covering the other spelling on a volume that treats the two as one.
- It no longer covers the other spelling, and uniterm asks again.

The answer follows in part from "How an exact comparison treats the two forms".

### Whether one saved approval may hold both forms

`ReadScope.init(approved:)` and `ControllerPackage/StrictJSON.swift`, lines 146-147, refuse it today. A share that
holds both folders can only be approved for both if the saved form can list both. It is a saved-format question under
`docs/saved-state.md`.

- Refuse it, as today.
- Allow it. What an older build does with such a file is then part of the answer.

### What `.exact` does where there is no volume to ask

The callers of `.exact` include `ReadScope.isCovered`, `ReadAccess.mayShow`, `HostLaunchScope.allows`, `LinkedFolders`,
and the policy file's reader. Some compare path strings with no volume at hand. The bug file names the question and no
candidates. These two follow from the comparison question:

- Compare bytes.
- Normalize, as today.

### How the maps of resolved folders are keyed

Comparing map keys by bytes is not a change to the keys alone. On APFS, `ReadScope.union` keeps one directory for the
two spellings and lets the newer links win. With byte keys the newer links sit under the other spelling, and the
policy writer at `ControllerTrust/ControllerPolicyFile.swift`, lines 869-871, saves the old ones. Keys, `directories`,
`==`, and hashing change together.

- Key by bytes, and rework the union so the newer links win whichever spelling they came under.
- Key by whatever the exact comparison counts as one name on that volume.
- Keep `String` keys. Two runs that name the two forms then go on sharing one answer.

The answer depends on the comparison question and on "What an approval saved in the other form does".

### What becomes of the text and tests that say the two forms are one

A fix that compares bytes contradicts each of these. None may change as a side effect.

- `spec/proposals/UTERM-015-cross-applet-file-opening.md`, line 695.
- `Packages/UnitermKit/Tests/SourceAccessTests/ReadScopeTests.swift`, lines 90-95 and 144-146.
- `Packages/UnitermKit/Tests/SourceAccessTests/PathRelativePartTests.swift`, lines 44-51.
- `Packages/UnitermKit/Tests/ControllerTrustTests/LinkedFoldersTests.swift`, lines 183-190.
- UTERM-092, "How names are compared after the split", recorded as the autonomous proposal reviewer's decision.

The candidates:

- Each changes with the milestone that changes the code. UTERM-015 and UTERM-092 take a "Superseded in part" marker
  and a Decision Log entry.
- Each stays wherever the chosen comparison still holds for it, such as on APFS, and only the rest change.

Whether a controller package's skip folders stay equal in both forms on every volume is part of this question. The
doc says they are equal on purpose.

## Risks

- **An approval on APFS stops covering a folder it covers today** — likelihood: medium, impact: low. A user is asked
  again for a folder they approved in the other spelling. Mitigation: "What an approval saved in the other form does"
  decides it, and the check of what the system returns runs before any comparison changes.
- **The saved form of an approval changes in a way an older build cannot read** — likelihood: low, impact: medium.
  Mitigation: "Whether one saved approval may hold both forms" is answered under `docs/saved-state.md`, which says
  when a version is bumped and what a build keeps when it cannot read saved data.
- **The work guards a state that no real share produces** — likelihood: medium, impact: low. The reach rests on a
  hand-written NFS server. Mitigation: a milestone checks a real Linux export, and macOS's SMB client, before the
  approval code changes.
- **A caller of the comparison is missed** — likelihood: medium, impact: medium. A missed caller keeps the leak on
  one path. Mitigation: the list under Milestones, and a search for each comparison before a milestone is called done.
- **A scope is narrowed on a volume that treats the two forms as one** — likelihood: low, impact: medium. A file the
  user approved is then refused. Mitigation: `testCaseAndNormalizationFollowTheVolume` stays, and each comparison
  change has a test on APFS in both spellings.

## Milestones

None yet. The check and every open question change what is built, so milestones are written once they settle.

Whatever the answers, the work reaches these places, by the bug file's trace:

- `SourceAccess/PathComparison.swift`, `ReadScope.swift`, `ScopedOpen.swift`, and `ReadTrail.swift`.
- `ScriptHost/ScriptConsent.swift` and `ScriptHost/ScriptHost.swift`.
- `WindowKit/ExecLaunchAuthority.swift`.
- `ControllerTrust/ControllerPolicyFile.swift`, `ControllerPackage/ControllerDescriptor.swift`, and
  `ControllerPackage/StrictJSON.swift`.
- `ImageViewerModel/ImageListing.swift`, `FolderListing.swift`, `ImageViewerApplet/ImageViewerApplet+Prefetch.swift`,
  and `FitCache.swift`.
- The lookup helper's wire, if it reports a second fact.
- A regression test for each symptom, written first and failing on the present code. The repro in the app needs a
  mount that holds both names.

## Decision Log

- 2026-12-31: a proposal carries the bug on names that differ only in Unicode form. It holds the open points as
  questions, starting with the check of what the system returns for each spelling.

## References

- [Names that differ only in Unicode form count as one](../bugs/20261224-names-that-differ-only-in-unicode-form-count-as-one.md)
- [ADR-19](../adr/ADR-19-exact-file-names.md): P1, which the bug file cites for an open that reaches another file
- [UTERM-015](UTERM-015-cross-applet-file-opening.md): scopes compare "as APFS does"
- [UTERM-092](UTERM-092-split-paths-by-bytes.md): "How names are compared after the split"
- `docs/saved-state.md`
- `docs/scripting.md`, "Remembered Folders and Links"
