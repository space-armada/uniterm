# Open With refuses a file that Open accepts

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** File > Open With lets the user pick which applet opens one file, and save that pick for the file's exact type
(`spec/proposals/UTERM-015-cross-applet-file-opening.md:166`).
**Reach:** a user who runs File > Open With (`Commands/StandardCommands.swift:64`) on a file that another installed app
has typed outside every declared type. UTERM-015 records `README.md` typed as `com.unknown.md`
(`spec/proposals/UTERM-015-cross-applet-file-opening.md:1221`).
**Estimate:** medium; no open design decisions. "Decided 2026-12-31" settles the saved choice. See "Triage 2026-12-31"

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

## Critique 2026-12-30

A second reading upheld the report, by reading the code and the specs. No test was run and the refusal was not
reproduced. A type query on this Mac answered `net.daringfireball.markdown` alone for `md`, so this Mac does not show
the state now.

It is not by design. UTERM-015, lines 1220-1223, records the user choosing the fallback over leaving the refusal, for
an open from Finder. UTERM-073, lines 95-98, describes Open With's refusal under "Leaves undone".
`testNoCandidatesMeansNoChooser`, at line 123 of `OpenWithTests.swift`, covers an empty list only. Line 56 of UTERM-073
is about showing stored choices, and its log at lines 260-264 ties it to a list for undeclared types. It does not
settle routing.

What the triage above leaves out of each option:

- Option 1 reverses an accepted check of an implemented proposal. UTERM-073, line 185, says "A saved choice for a type
  that a file matches only through its extension never decides where the file opens", and lines 198-200 record it as
  held by a test. So option 1 amends that line, and the question to the user names the reversal. The matching check at
  line 519 of UTERM-015 needs an amendment under either option.
- Option 2 takes more than hiding the save. `OpenWithModel.storedChoice`, at lines 153-160 of `OpenWith.swift`, answers
  `.used` whenever the stored applet is a candidate. With the fallback's list, an entry already stored for that type
  would show as used and come selected, though routing ignores it. Option 2 reports it as `.unused`, and the line's
  "saving a new choice" wording must not show.

The size is medium, not small. The fix spans FileRouting and WindowKit, changes routing or the chooser's model, and
amends one or two proposals. `savedAppletTypeID(forType:)`, at line 147 of `FileRouter.swift`, has the same gap, and
only a test was found calling it.

The critic agrees with option 1. It keeps the exact type as the key, and makes "Always use" do what it says.

## Decided 2026-12-31

The user answered on 2026-12-31: Open With lists the applets for a file matched only through its extension, and its
"Always use" box works there. Opening such a file uses the choice saved for its exact type, when that applet can open
the extension. This replaces the check at line 185 of UTERM-073, that such a saved choice never decides where a file
opens.

No design call is left open here. UTERM-073 and UTERM-015 need amendments.

## Triage 2026-12-31

Traced again, not run. The bug is still present. `candidates(forType:)` reads only the file's own type, and
`decision` reads a saved choice only when that type matches. A Swift test cannot run on this Mac without the VM, and a
reproduction needs a new test. The fix's regression test, run before the fix, is that reproduction.

The fix:

- `FileRouter.swift`: one helper gives the claims of the file's own type, or of its extension's types when the own type
  has none. `decision`, `candidates`, and `savedAppletTypeID` use it. `decision` then reads the saved choice for the
  exact type in both cases. A choice saved for an extension's type still decides nothing.
- `RoutedOpener.swift`: the Open With path passes the extension from the look's facts, which is a link target's, as Open
  does.
- `OpenWith.swift`: the doc comment on `candidates` names the extension's types.
- `FileRouterTests.swift`: `testASavedChoiceNeverDecidesAFileMatchedOnlyThroughItsExtension` splits. A choice for the
  exact type now decides, and one for the extension's type still does not.
- A test through `openWithChoice` in `RoutedOpenerTests.swift`, and the `candidates` calls in other tests.
- UTERM-015: lines 166 and 519. UTERM-073: line 185, the "Leaves undone" note at line 95, the risk at line 162, and the
  As built line at 199.

The saved value keeps its shape, so no version or key changes. An entry already stored for such a type starts to take
effect, as the decision says.

## Fix note 2026-12-31

Open With now lists the applets for a file that only its extension matches, and "Always use" saves a choice that Open
then follows. That holds wherever the router is used, `uniterm open`, script opens, and Launch Services opens included.
A choice saved for the extension's type still decides nothing. An entry already stored for such a file's exact type
starts to take effect. An older build ignores it and leaves it on disk.

Files changed:

- `Packages/UnitermKit/Sources/FileRouting/FileRouter.swift`: opening and Open With share one fallback. `candidates`
  and `savedAppletTypeID` now require the extension.
- `Packages/UnitermKit/Sources/FileRouting/OpenWith.swift`: doc comments.
- `Packages/UnitermKit/Sources/WindowKit/RoutedOpener.swift`: the Open With path passes the extension.
- `Packages/UnitermKit/Tests/FileRoutingTests/FileRouterTests.swift`,
  `Packages/UnitermKit/Tests/WindowKitTests/RoutedOpenerTests.swift`, and
  `Packages/UnitermKit/Tests/AppletCatalogTests/BuiltInAppletsTests.swift`.
- UTERM-015 and UTERM-073: change markers and Decision Log entries.

Left undone, with its reach unproven: another app may give one type to two extensions, while the chosen applet claims
the types of only one. For the other extension, the chooser then says "This version of uniterm does not use it"
(`OpenWithChooser.swift`, `unusedChoiceLine`). That line is false there, since the choice still works for the first
extension, and Clear Saved Choice would remove it. No real app is known to do this. The wording is unchanged.
