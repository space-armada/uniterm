# The canvas names its click event `click` while sibling applets name events in the past tense

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Estimate:** large, since it renames ten published event names, the canvas's and nine of the browser's; no open
design decisions. See "Estimate 2026-12-31".
**Purpose:** an exec driver that owns a canvas scene hears the user's clicks on it, per
`spec/proposals/UTERM-010-canvas-applet.md` "Interaction" (line 66) and the event's summary in `CanvasApplet/CanvasSchema.swift` (lines 310 to 314).
**Reach:** an author of an exec driver that owns a canvas scene: the driver commits a scene, the user clicks it, and
`CanvasApplet/CanvasApplet.swift` line 444 sends `click`. Only a driver written to match `clicked` misses it. No such
driver is known.
**Observed:** 2026-12-24

## Observed

Found by a survey of the interfaces uniterm offers to scripts and programs against ADR-17, principle P3. The ADR is
`spec/adr/ADR-17-interface-consistency.md`, and its status is accepted. P3 says one thing keeps one name and is
handled the same way throughout those interfaces.

An applet's events tell a driver what happened. The other applets that declare events in their schema name each one in
the past tense. The browser's page events do not all do so. See "Is it a bug?". The canvas names its click event
`click`:

| Applet | Event |
|--------|-------|
| Map viewer | `map-clicked`, `pin-selected` |
| Image viewer | `shown` |
| Canvas | `click`, `export-finished` |

The canvas's own second event, `export-finished`, is in the past tense too. An author who knows `map-clicked`
would guess `clicked` for the canvas, and that name matches no event.

## Cause

Paths are under `Packages/UnitermKit/Sources/`.

- `CanvasApplet/CanvasSchema.swift`, line 310: the event is named `click`. Line 324 names `export-finished`.
- `MapViewerApplet/MapViewerApplet+Remote.swift`, lines 639 and 651: `map-clicked` and `pin-selected`.
- `ImageViewerApplet/ImageViewerApplet+Remote.swift`, line 414: `shown`.

## Repro

Read the `events` list of each schema above.

Expected: every event named in the same tense.

Actual: `click` in the canvas, and the past tense everywhere else.

## Fix

No fix has been chosen. It needs one design call: which form an event name takes. The options are the past tense in
every applet, which renames the canvas's event to a name such as `clicked`, or the bare verb in every applet, which
renames the other four.

The scripting and driver interfaces are external wires at version 0. Under ADR-13, carve-out C1, a rename may land
in place, without a new version.

## Chosen fix

Chosen 2026-12-24: every applet names its events in the past tense. The canvas's `click` event becomes `clicked`.

## Is it a bug?

Checked 2026-12-29.

Yes. `docs/interface-guidelines.md` line 116 says an event is named in the past tense, and gives `clicked` as an
example. ADR-17 P3 says an interface a program uses names one kind of thing the same way throughout.

Who hits it: an author of an exec driver that owns a canvas scene. The driver receives the event as `click`. A driver
written to match `clicked` receives nothing it recognizes, with no error. A script is not affected, since it reads
clicks with `next-clicks`.

The case that it is harmless: the schema declares `click`, two tests and the `driver.pl` fixture use it, and UTERM-010
records it as built. An author who reads the schema gets the right name. The harm is only to one who guesses. That
case does not hold. UTERM-010 records what was built and gives no reason for the name. The guideline is later and names
the standard. The harm is small.

Ran on 2026-12-29 in the VM: `CanvasClickTests/testAClickReachesTheOwnersDriverAsAnEventWithItsPositionRevisionAndShape`
and `CanvasClickTests/testTheClickEventIsDeclaredAndItsExampleFitsIt`, 2 tests, 0 failures. They assert that the
driver's sink receives `click`. The app build succeeded. The rest was traced, not run.

The claim that every other applet uses the past tense is wrong for the browser. `BrowserApplet/BrowserEvents.swift`
names these page events, which a script reads with `next-events`: `server-redirect`, `console-message`,
`uncaught-exception`, `console-watch`, `network-control`, `debugger`, `network-request`, `network-response`, and
`network-watch`.

## Open decisions

1. Rename the canvas's `click` to `clicked`. This is the recorded choice and the guideline's own example. It changes a
   published script interface. It lands in place at version 0, with no alias. An older driver that matches `click` stops
   acting on clicks without an error.
2. Whether this fix also renames the browser's page events listed above. The chosen fix says every applet, which reads
   as including them. They need a name each, and some report a state and not one happening, such as `console-watch`.

## Recorded decisions

Checked 2026-12-30. No ADR or Decision Log entry under `spec/` was found that settles the tense of an event name, or
this rename. ADR-17 P3 (lines 42 to 45) asks for one name for one thing and says nothing of tense.

The "Chosen 2026-12-24" line above is recorded, cites no answer from the user, and who made it is not confirmed. The
past-tense rule in `docs/interface-guidelines.md` line 116 came with the commit "Add script and program interfaces to
the interface guidelines", whose message cites no answer from the user either.

Related entries:

- `spec/proposals/UTERM-010-canvas-applet.md` line 530, an As built note: a driver gets each click as a `click` event.
- The same file, line 1085, a Decision Log entry marked "work-queue, best guess, addition": it adds `export-finished`.
- `spec/proposals/UTERM-008-map-viewer-applet.md` line 461, an As built note: `map-clicked` and `pin-selected`.
- `spec/proposals/UTERM-019-browser-automation.md` lines 651 to 653, a settled decision marked autonomous: "A changed
  event shape takes a new event name. The old name is retired and refused by name, so an old script never gets a new
  shape under an old name." It covers shape changes, not renames. It bears on decision 2, since a script waits for a
  browser event by its name.

`CanvasClickTests` lines 88, 90, and 119 assert the name `click`.

## Fix outline

- Change `CanvasApplet/CanvasSchema.swift` line 310 and `CanvasApplet/CanvasApplet.swift` lines 430 and 444.
- Change `Tests/ExecTestSupport/Fixtures/driver.pl` line 229, `Tests/CanvasAppletTests/CanvasClickTests.swift`, and
  line 219 of `Tests/WindowKitTests/CanvasWindowTests.swift`.
- Regression test: change `CanvasClickTests` to expect `clicked` first, and see it fail.
- Test classes: `CanvasClickTests` and `CanvasWindowTests`. No UI test names the event. Three tests in
  `UITests/CanvasUITests.swift` (lines 149, 165, and 188) receive it through `driver.pl`, so they are reached too.

## Critique 2026-12-30

A second reading upheld the report and found no further design call. It corrects these points above:

- The guideline is weak evidence apart from the recorded choice. The commit that added line 116 of
  `docs/interface-guidelines.md` landed within a minute of the one that recorded the chosen fixes. No applet has an
  event named `clicked`, so the guideline's example assumes this rename.
- The authority for a change in place is not ADR-13 C1. ADR-13 P4, lines 26-28, leaves an applet's command schema to
  its own rule. `AppletCommandSchema.swift`, lines 193-195, and UTERM-063, lines 244-247, give that rule: at 0.0 a
  change lands in place. The canvas schema is at 0.0, at line 171 of `CanvasSchema.swift`. The conclusion stands.
- A driver that still matches `click` cannot be warned through the schema. Its `retired` list covers command names
  only, at lines 243-244 of `AppletCommandSchema.swift`.
- "the past tense everywhere else" under Repro is false for the browser. Its nine names are in `BrowserEvents.swift`,
  lines 10-29.
- A rename of the browser's events also reaches `docs/scripting.md`, lines 1265-1267 and 1565-1638.
- `docs/interface-guidelines.md` needs no edit, since it already says `clicked`. `CanvasUITests.swift` needs a run and
  no edit.

The harm is small. A driver that owns a scene gets `click` today, and only one written to match `clicked` misses it.

## Decided 2026-12-31

The user answered on 2026-12-31: the canvas's `click` event is renamed `clicked`. A driver that matches `click` stops
hearing clicks until it is updated.

Still open: whether the browser's page events that are not in the past tense change too.

The user also answered on 2026-12-31 that the browser's nine page events are renamed too, with an old name refused by
name:

| Today | New name |
|---|---|
| `server-redirect` | `server-redirected` |
| `console-message` | `console-message-logged` |
| `uncaught-exception` | `uncaught-exception-thrown` |
| `network-request` | `network-request-sent` |
| `network-response` | `network-response-received` |
| `console-watch` | `console-watch-changed` |
| `network-watch` | `network-watch-changed` |
| `network-control` | `network-control-changed` |
| `debugger` | `debugger-changed` |

No design call is left open here.

## Estimate 2026-12-31

The bug still reproduces. `CanvasClickTests` and `BrowserEventsTests` ran in the VM on 2026-12-31, 32 tests with 0
failures. They assert the names `click` and `server-redirect`.

"Decided 2026-12-31" settles both entries under "Open decisions". Its closing lines supersede its own "Still open"
sentence. The size is large only because the change renames published names. Under `CLAUDE.md` "External Versions", it
lands in place at version 0.

What is left follows from the recorded answers and existing code, so none of it is a design call:

- A script passes an event name in only two places, `browser/wait-for` and the `:stop-on` of `browser/each-event`, both
  in `CJanet/uniterm_janet.c`. Those are where an old name is refused by name, before the `:hidden-kind` check. That
  check would otherwise blame the script's permissions, and an old `:stop-on` would never match.
- The refusal is a `:bad-argument` failure that names the new name, as other retired forms name their replacement.
- A script that compares `(event :kind)` in its own handler cannot be refused, and neither can a program that reads
  `next-events` replies itself. An old name there stops matching with no error, as the canvas's `click` does for a
  driver.

The fix touches these files:

- `CanvasApplet/CanvasSchema.swift`, `CanvasApplet/CanvasApplet.swift`.
- `BrowserApplet/BrowserEvents.swift`, the command summaries in `BrowserApplet/BrowserApplet+Remote.swift`, and the
  docstrings and two helpers in `CJanet/uniterm_janet.c`.
- `docs/scripting.md`.
- `Tests/ExecTestSupport/Fixtures/driver.pl`, `CanvasClickTests`, `CanvasWindowTests`, the `BrowserAppletTests` that
  assert the old names, `UITests/BrowserFullscreenUITests.swift`, and `UITests/BrowserRemoteUITests.swift`.

Regression tests: `CanvasClickTests` expects `clicked`, the browser tests expect the new names, and a script test
expects `wait-for` and `:stop-on` to refuse an old name.

## Critique 2026-12-31

A second reading of the code, the docs, and the history upheld the report. It ran no test. It found no open design
call. The bug is held back from an unattended fix by its size alone, since it renames published event names.

The "Still open" sentence under "Decided 2026-12-31" is the older of two records. The later commit "Record the user's
choices on browser event names, the Cmd-0 keys, and the unreachable buttons" added the user's answer, the table of
nine names, and "No design call is left open here." below it.

The Purpose and Reach lines cover the canvas alone. The browser half reaches a script's author who uses
`browser/wait-for`, `:stop-on`, or `(event :kind)`, and a native controller that reads `next-events`.

Corrections to the estimate.

- The refusal is a `:bad-argument` struct, as every `uniterm/browser` helper failure is. The retired forms in
  `uniterm_janet.c` are not the precedent: `refuse_retired_target`, at line 581, and the refusals at lines 1160-1164
  panic with a plain string.
- Only the nine retired names are refused. Whether a hidden or misspelled `:stop-on` kind raises `:hidden-kind` is
  open in UTERM-093, and this fix adds no general check that would settle it. The comparison runs after
  `(string kind)`, and in `each-event` before the first event is handled.
- A site the estimate misses: `await-debug-result`, at `uniterm_janet.c`, line 3497, passes the literal `"debugger"`
  to `await-handle`. Left as it is, every call raises `:hidden-kind` at once, even with browser debug granted. The
  only test that calls it expects `:hidden-kind`, so it passes either way. The fix needs a new positive test.
- Assertions that an old name is absent stay green and prove nothing after the rename: `BrowserEventHubTests.swift`,
  line 199, and `BrowserConsoleTests.swift`, lines 292, 362, and 365. They change by hand.
- Names a search and replace must leave: the capabilities `browser/network-control` and `browser/debugger`, the
  permission `browser-network-control`, and JavaScript's `debugger` statement. In `BrowserRemoteUITests.swift` only
  line 253 names an event.
- Text a search for the hyphenated names misses: "A debugger event" in `BrowserApplet+Remote.swift`, lines 942, 949,
  995, 1006, and 1015, and in `uniterm_janet.c`, lines 3399 and 3495; `docs/scripting.md`, lines 1664-1693; and the
  doc comments in `BrowserApplet+Debug.swift`, line 9, and `BrowserApplet+NetworkControl.swift`, line 10.
- `BrowserEventReaderDocsTests` pins two sentences of the `wait-for` entry in `docs/scripting.md`. They stay word for
  word.

Records. UTERM-010 and UTERM-020 are `implemented`, so their As built lines stay. Each affected milestone or decision
takes the marker "Changed by the user on 2026-12-31; see Decision Log." and a Decision Log entry of that date that
says "Changed by the user". UTERM-093 is a draft that builds on this rename, so this lands first, and its
Dependencies text and cited line numbers are updated after.

The limit to tell the user: a script that compares `(event :kind)` itself, or a program that reads raw `next-events`
replies, cannot be refused. An old name there stops matching with no error. UTERM-063 allows that at version 0.

## Decided 2026-12-31, to build

The user answered on 2026-12-31: build the event renames now. No design call is open. "Critique 2026-12-31" lists the
corrections the build follows.

## Fixed 2026-12-31

The canvas's `click` event is now `clicked`, and the nine browser events have the names in the table above.
`browser/wait-for` and `each-event`'s `:stop-on` refuse an old browser name with `:bad-argument`, which names the new
one. A driver that matches `click`, a handler that compares `(event :kind)` with an old name, and a program that reads
raw `next-events` replies get no refusal and match nothing. `browser/await-debug-result` waits for `debugger-changed`.

The exec wire's retired-name table gained no entry. It refuses what a driver sends, and no driver message carries an
event name.

Changed, under `Packages/UnitermKit/Sources/`: `CanvasApplet/CanvasSchema.swift`, `CanvasApplet/CanvasApplet.swift`,
`BrowserApplet/BrowserEvents.swift`, `BrowserApplet/BrowserApplet+Remote.swift`, `BrowserApplet/BrowserApplet+Debug.swift`,
`BrowserApplet/BrowserApplet+NetworkControl.swift`, and `CJanet/uniterm_janet.c`. Also `docs/scripting.md`, the tests,
and `driver.pl`. UTERM-010 and UTERM-020 carry Decision Log entries, and UTERM-093's dependency text and line numbers
are updated.
