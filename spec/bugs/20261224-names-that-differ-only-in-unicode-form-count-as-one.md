# Names that differ only in Unicode form count as one

**Status:** proposed. [UTERM-096](../proposals/UTERM-096-compare-names-as-their-volume-does.md) carries it.
**Observed:** 2026-12-24
**Purpose:** two names count as one only when the volume holding them says so, so that another spelling neither widens
nor narrows what an approval covers, per `Packages/UnitermKit/Sources/SourceAccess/PathComparison.swift:5-10` and
`docs/scripting.md:970`.
**Reach:** a person whose NFS share holds both forms of one folder name, as a server that compares bytes allows, and who
approves a program to read one of them, allows a launch in a pane for one, or opens its images. The Mac's NFS client
keeps the two apart. See "Verified 2026-12-31".
**Estimate:** large. Open decisions: how an exact comparison treats the two forms, what an approval already saved in
the other form does, and how to tell which volumes keep the two apart.

## Observed

A name such as `café` can be written with one character for the `é`, or with an `e` and a combining accent. The bytes
differ. APFS treats both as one name. A volume that compares bytes, as some network mounts may, can hold both as two
files. uniterm still treats them as one there:

- A program approved to read one folder asks for the other. The request counts as covered, so no question is asked.
- An open inside the second folder is looked up in the first, so a file other than the one named opens.
- "Allow in this pane" for one program or folder also covers a launch that names the other.
- The image viewer lists only one of two such images, or moves the selection from one to the other.

## Verified 2026-12-28

A temporary package test in the VM, removed afterwards, showed the following. It used path strings and no volume.

- A scope for the composed folder covers a scope for the decomposed one, contains a path in it, and lets
  `ReadAccess.mayShow` disclose a source in it. The last is a second leak: a controller would be told the title and
  directory of a pane whose file is in the other folder.
- `ScopedOpen.start` puts a request for the decomposed folder into the composed root's resolved path.
- A scope cannot list both forms, and the union of two such scopes keeps one directory.
- Two images that arrive in separate scan batches are listed as one. Two in one batch are both listed, and a lookup of
  the second finds the first.

Traced, not run: the approval panel, the walk that opens the file, the launch grant, and the maps of resolved folders.
Those maps are keyed by the folder as written, so two runs that name the two forms share one answer.

## Is it a bug?

Yes, on a volume that can hold both names. The contract is the first line of `PathComparison`'s doc comment: two names
are told equal "as the volume holding them tells them". `testCaseAndNormalizationFollowTheVolume` in
`ScopedLookupOpenRefusalTests.swift` says a file in another normalization opens "exactly when the volume says the names
are equal". `docs/scripting.md`, under "Remembered Folders and Links", says names compare by the folder's own volume
rule. Opening another file than the one named also breaks ADR-19 P1, though that ADR does not say when two names count
as the same.

The case for leaving it: UTERM-015 and the `ReadScope` header say scopes compare "as APFS does". The
`PathComparison` comment gives APFS as its model. On APFS the behavior is right. That does not settle other volumes,
since the code already asks each volume for its case rule.

Who hits it is narrow. On 2026-12-28, ExFAT, UDF, MS-DOS, case-sensitive HFS+, and case-sensitive APFS disk images each
refused the second name. So it takes a file system that compares bytes, such as an NFS share from a Linux server, that
holds both forms side by side. An NFS mount does, as "Verified 2026-12-31" shows. Whether macOS's SMB client keeps the
two forms apart is not checked. A scope must also name a folder inside `/Volumes` or `/Network` to reach a share
mounted there.

## Triage 2026-12-30

Traced, not run. `PathComparison.key` still normalizes for every comparison, and `Grant.covers` and the image listings
still compare with `==`, so the code behind "Verified 2026-12-28" is unchanged in what it does.

Every symptom needs one folder that holds both forms of a name, and no volume that macOS mounts has been shown to hold
both. The local `mount_nfs` manual page offers `nfc` as an option that converts names before they are sent. That
suggests the client otherwise sends them as given, and it is not a test of a mount.

UTERM-092, "How names are compared after the split", keeps a composed and a decomposed spelling equal, and
`PathRelativePartTests.swift:48-50` asserts it for `.exact`. That decision is recorded as the autonomous proposal
reviewer's, for the change to how paths are split. It is not read here as making the behavior intended on a volume that
holds both, since the `PathComparison` doc comment says the volume decides. A fix by option 2 below would reverse it.

## Verified 2026-12-31

A small NFSv3 server on the Mac, comparing names by bytes, served `café/inside.txt` under both forms with different
content. macOS 27.0 mounted it with `mount_nfs` and no `nfc` option.

- The mount listed both folders, with two inode numbers, and each read its own content.
- The client sent each name to the server with the bytes the caller gave.
- `pathconf` said the volume is case-sensitive, as the server had declared.
- `PathComparison.swift` and `PathNames.swift` from the current tree, compiled with `swiftc` into a small program, read
  the two folders as different and still reported a file in the decomposed one as inside the composed one.

The server stood in for a Linux export. No Linux server, SMB share, or run of the app was tried.

The SDK's `sys/attr.h`, `sys/unistd.h`, and `sys/mount.h` name no query for whether a volume tells the two forms apart.
Two ways to learn it without one are untried: go by the file system type from `statfs`, or check whether both spellings
open the same file.

One place keeps the two forms equal on purpose. `docs/scripting.md:541` says a controller package's skip folders treat a
decomposed spelling as the composed one on every volume, so that the signer, the reader, and the copy agree.

## Cause

- `key(_:)` in `Packages/UnitermKit/Sources/SourceAccess/PathComparison.swift` always normalizes, even for
  `.exact`. Its doc comment says a spelling can neither widen nor narrow a scope. `isCovered(by:)` in `ReadScope.swift`
  and the root lookup in `ScopedOpen.swift`, both beside it, compare through it.
- The maps of resolved folders are keyed by `String`. They are in `ReadScope.swift`, `ScriptHost/ScriptConsent.swift`,
  and `ScriptHost/ScriptHost.swift`.
- `Grant.covers` in `WindowKit/ExecLaunchAuthority.swift:48` compares the program and the folder with `==`.
- `ImageViewerModel/ImageListing.swift:31` and `:61`, `FolderListing.swift:52` beside it, and
  `ImageViewerApplet/ImageViewerApplet+Prefetch.swift` compare names with `==` and a `Set<String>`.

## Repro

Not run in the app. On a mount that holds both names, such as an NFS export from a server that compares bytes, make
both folders, approve a controller for one, and have it ask to read the other. Expected: uniterm asks. Actual, by the
trace and the checks above: it reads without asking.

## Fix

Compare launches, map keys, and listed names by their UTF-8 bytes, as the File Explorer does. An exact comparison of
paths needs a design call, since an approval on APFS may be written in either form:

1. Normalize only where the volume is known to treat the two forms as one, and compare bytes where that is not known.
   It never widens a scope on a share, and an approval on APFS keeps covering both spellings.
2. Compare bytes everywhere. It never widens a scope, and an approval on APFS written in the other form asks again.
3. Keep the behavior. An approval can then cover a folder the user did not see.

## Critique 2026-12-31

A second reading of the code, the docs, and the specs upheld the report. It ran nothing. It corrected and added to the
triage above.

Reach. The NFS check shows what the Mac's client does, against a hand-written server. It does not show how a real share
comes to hold both forms. A likely producer is a Linux user and a Mac program that each create the same name on one
export. That part is not checked. A real Linux export would settle it.

Text and tests that say the two forms are one. A fix that compares bytes contradicts each of them, so the design must
say so, and must not change them as a side effect.

- `spec/proposals/UTERM-015-cross-applet-file-opening.md`, line 695: scope and path compare "as APFS does".
- `Packages/UnitermKit/Tests/SourceAccessTests/ReadScopeTests.swift`, lines 90-95 and 144-146.
- `Packages/UnitermKit/Tests/SourceAccessTests/PathRelativePartTests.swift`, lines 44-51.
- `Packages/UnitermKit/Tests/ControllerTrustTests/LinkedFoldersTests.swift`, lines 183-190.
- UTERM-092, "How names are compared after the split". Both options in "Fix" reverse it for some caller, not only
  option 2, since option 1 also compares bytes where the volume is not known.

Decisions the triage missed or misjudged.

- Comparing map keys by bytes is not trivial. On APFS, `ReadScope.union` keeps one directory for the two spellings and
  lets the newer links win. With byte keys the newer links sit under the other spelling, and the policy writer at
  `ControllerTrust/ControllerPolicyFile.swift`, lines 869-871, saves the old ones. Keys, `directories`, `==`, and
  hashing change together, and they depend on the first two decisions.
- Whether one saved approval may hold both forms. `ReadScope.init(approved:)` and `ControllerPackage/StrictJSON.swift`,
  lines 146-147, refuse it today. It is a saved-format question under `docs/saved-state.md`.
- What `.exact` does where there is no volume to ask. Its callers include `ReadScope.isCovered`, `ReadAccess.mayShow`,
  `HostLaunchScope.allows`, `LinkedFolders`, and the policy file's reader.
- A further option: compare resolved real paths by bytes. The lookup helper returns the name as stored, at
  `LookupServing/LookupOperations.swift`, lines 329-336. If both spellings on APFS resolve to one stored name, bytes
  are right on every volume, and nothing asks a volume which forms it keeps apart. Not confirmed. Check first what
  `F_GETPATH` returns on APFS and on NFS.
- Checking whether both spellings open the same file looks at a name the user may not have approved, which UTERM-015's
  As built text rules out for the scoped open.

More files the fix would touch: `ControllerPackage/ControllerDescriptor.swift`, `ControllerPackage/StrictJSON.swift`,
`SourceAccess/ReadTrail.swift`, and the image viewer's `FitCache.swift`, lines 43-60. That cache matches by name and
modification time, so two such images with one time can show each other's cached picture. A second fact from the
lookup helper would change its wire.

Comparing launch grants and listed image names by bytes needs none of these decisions. Built alone, it would leave the
approval leak and the wrong-file open in place.

## Decided 2026-12-31, to open a proposal

The user answered on 2026-12-31: a proposal carries this bug. It holds the open points as questions, starting with the
check of what the system returns for each spelling.
