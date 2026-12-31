# Open With refuses a file that Open accepts

**Status:** open
**Purpose:** File > Open With lets the user pick which applet opens one file, and save that pick for the file's exact type
(`spec/proposals/UTERM-015-cross-applet-file-opening.md:166`).
**Reach:** a user who runs File > Open With (`Commands/StandardCommands.swift:64`) on a file that another installed app
has typed outside every declared type. UTERM-015 records `README.md` typed as `com.unknown.md`
(`spec/proposals/UTERM-015-cross-applet-file-opening.md:1214`).
**Estimate:** small; one open design decision, whether a saved choice applies to a file matched through its extension

## Observed

A file whose own type matches no applet, but whose extension does, opens with Open. Open With says no applet can open it.
An example is a `.md` file that another app has given a type unrelated to Markdown and text.

## Cause

`FileRouter` in `Packages/UnitermKit/Sources/FileRouting/FileRouter.swift` falls back to the types of the file's
extension when the file's own type matches nothing. `candidates(forType:)` has no such fallback, and the Open With path
in `Packages/UnitermKit/Sources/WindowKit/RoutedOpener.swift` passes it only the file's own type.

## Repro

1. In a package test, make a router whose declarations claim Markdown, and a `.md` file whose own type is unrelated.
2. Route the file with Open. An applet is chosen.
3. Ask for the Open With list of the same file.
4. Expected: the applets that Open would consider. Actual, by the code: an empty list, and the file is refused.

## Fix

Give the Open With list the same fallback that Open uses, from one shared place.

## Triage 2026-12-30

Traced, not run. The bug is still present. `candidates(forType:)` reads only `claims(forType:)`, so the list is empty,
`OpenWithModel.init` returns nil, and `choose(for:)` in `RoutedOpener.swift` reports the type as unsupported. The later
change "Order the Open With list by specificity and rank" changed only the order.

On this Mac, `mdls` now types the repo's `README.md` as `net.daringfireball.markdown`, so that file does not show the
bug here. The state still arises wherever another app's type wins an extension.

### Open design decision: the saved choice

The fix alone would show "Always use" for these files, and the save would do nothing. `FileRouter.decision` reads a saved
choice only when the file's own type matches (`FileRouter.swift:80`).

1. Recommended: routing honors a choice saved for the file's exact type when the applet is among the extension's
   claimants. The control then does what it says.
2. Open With does not offer to save for these files. The user picks again each time, and the chooser may need wording
   that says why.

Recorded decisions that bear on it:

- `UTERM-015:162-165`: the extension fallback, and "the saved choice still keys on that exact type". The Decision Log at
  `UTERM-015:1220` credits the fallback to the user. It credits nobody with a rule that ignores saved choices for these
  files.
- `FileRouterTests.swift:129-143` asserts that no saved choice decides a file matched only through its extension. Option 1
  changes this test.
- `UTERM-073:95-98`, under an autonomous decision, records that Open With refuses such a file and that routing never acts
  on a choice saved for its type. It is a "Leaves undone" note, not a statement that the refusal is intended.
- `UTERM-073:56`, decided by the user on 2026-12-08: "Nothing more is built for a choice saved for a type no applet in
  this build declares". It was settled for that proposal's chooser line. Option 1 acts on such a choice, so the user
  should see this line when deciding.

Either option also needs `UTERM-015:166`, "lists every applet that declares the file's type", amended to cover the
extension's types. No ADR or other Decision Log entry on the saved choice for these files was found.
