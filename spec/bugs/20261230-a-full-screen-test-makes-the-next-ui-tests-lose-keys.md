# A full-screen UI test makes the next UI tests lose their keys

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Estimate:** small; no open design decisions. See "Triage notes".
**Purpose:** a UI test's result should depend on uniterm, not on the test before it, per "Failures" in the coding
standards' `practices/testing.md`.
**Reach:** anyone who runs these classes together in the UI-test VM, such as to retake the review screenshots. CI's shards
were not checked.
**Harm:** three tests fail with nothing wrong in what they test, and their review screenshots are not taken.

## Observed

`PaneInspectorUITests/testThePanelShowsOverAFullScreenWindow` passes. The next three tests then fail:

| Test | Failure |
|---|---|
| `PaneTreeUITests/testASplitThatDoesNotFitIsRefusedWithAMessage` | The "not enough room" message never came after Cmd-D |
| `PaneTreeUITests/testSplitsNestAndEachPaneRunsAShell` | "Settings never opened" after Cmd-comma |
| `PendingRequestsUITests/testTheExternalSheetsAndBadgeForReview` | "the window never showed the request" after a typed command |

The tests after those three pass.

## Cause

The trigger is confirmed. The mechanism is not.

- The full-screen test clicks the window's full-screen button, takes its screenshot, and ends. It never leaves full screen,
  so uniterm is terminated while it fills the screen.
- Each later test launches a new uniterm, which receives keys at first. Then the keys stop, partway through. In the third
  test they stopped in the middle of a typed word.
- The `input-recording` lines show no key dequeued after that point. The log holds no quarantine line for those processes.
  uniterm's window was still key.
- `testmanagerd` still logged most of the lost keys as "confirmed by AX Notification". Its notifications at that point came
  mostly from `ThemeWidgetControlViewService`, an AppKit helper, and not from uniterm. That does not prove the keys went to
  the helper.

From the first full run, on 2026-12-31 in UTC:

```
05:18:20.870 Test end: -[PaneInspectorUITests testThePanelShowsOverAFullScreenWindow]
05:18:21.996 uniterm[4190] type=keyDown key_window=1477 key_code=36        (Return, the last key press received)
05:18:27.548 Issue in -[PaneTreeUITests testASplitThatDoesNotFitIsRefusedWithAMessage]
05:18:35.168 Event 24395: confirmed implicitly by confirmation delay timeout of 5.00s
05:18:43.778 uniterm[4264] type=keyDown key_window=1511 key_code=15        (r, partway through a typed command)
05:18:48.839 Event 24437: confirmed implicitly by confirmation delay timeout of 5.00s
```

`ShortcutOwnershipUITests` in `spec/flaky-tests.md` has the same symptom, with notifications from a process it could not
name. Whether a full-screen test ran before it was not checked.

## Repro

```sh
UI_TEST_RUNNER=vm make test-app-select UI_TESTS='PaneInspectorUITests/testThePanelShowsOverAFullScreenWindow PaneTreeUITests/testASplitThatDoesNotFitIsRefusedWithAMessage PaneTreeUITests/testSplitsNestAndEachPaneRunsAShell PendingRequestsUITests/testTheExternalSheetsAndBadgeForReview'
```

- Expected: all four pass.
- Actual: the first passes and the other three fail. Without the first, the three pass.
- Recorded rate: the three failed in 3 of 3 runs with the full-screen test first. They passed in the 1 run without it.

## Fix first proposed

Make the full-screen test leave full screen, and wait for the window to return to its old size, before it ends. Then run the
command above. This is untested. If the three still fail, leaving full screen is not enough, and the cause is elsewhere.

Look for other tests that end in full screen, and give them the same ending.

## Workarounds

Run the three tests in a separate `make test-app-select`.

## Triage notes, 2026-12-31

These come from reading the sources. The repro was not run again, because both test VMs were busy. The outcome rests on
the recorded runs above. `UITests/` has no commit after the one the review screenshot retake added its own comment in,
"Name the hand-checks skill in the review screenshot comment". The kept log in `.build/DerivedData-test/` is from
2026-12-29 and holds none of these runs.

Three tests click the full-screen button and never leave full screen:

- `PaneInspectorUITests.testThePanelShowsOverAFullScreenWindow`, the recorded trigger.
- `PaneInspectorUITests.testPickModeCoversAFullScreenWindowAndPicksInIt`.
- `BrowserFullscreenUITests.testTheWindowInNativeFullScreenStillGetsThePageBack`.

No run is recorded that names the last two as a trigger.

The fix is one UI test helper that enters full screen and registers an `addTeardownBlock` that leaves it and waits for
the window's old size. All three tests use it. A teardown block also runs when a test fails partway, which an ending
written at the foot of the test does not, since `continueAfterFailure` is off. The helper goes in its own file under
`UITests/`, so it has known callers and is not a shared helper. The traffic lights hide in full screen, so how the
teardown leaves it is settled by the run.

The repro command is the regression test. It has to fail on the unfixed tree and pass with the fix. If it still fails
with the fix, leaving full screen is not enough, and the mechanism needs its own investigation.

## Critique 2026-12-31

A second reading of the test sources and the kept log upheld the report. It ran no UI test. The recorded runs show
that this test is the trigger. They do not show that ending in full screen is, since the test leaves two things behind
and no run has told them apart.

1. The window is still in full screen when the app is ended.
2. The pointer still rests where the green button was. That click, at `PaneInspectorUITests.swift`, line 291, is the
   test's last pointer action.

A second hypothesis, not confirmed: the next app's window opens with its green button under the resting pointer, macOS
shows its window-tiling menu there, and the keys go to it. Each new window is centered at a default size, so the
button should land in the same place. The first failing test never moves the pointer, and the other two lose their
keys before their first click. Not checked: that the frames coincide, and that the menu shows in the VM.

uniterm's own saved state cannot carry anything between tests. Each test gets new scratch folders for its defaults,
layout, and shell, teardown ends the app, and the main window is not restorable. What survives is outside uniterm: the
Space, the pointer's position, or `testmanagerd`.

So how the teardown leaves full screen decides what the fix proves. Leaving by Ctrl-Cmd-F keeps the pointer in place,
and leaving through a menu item moves it. Before the helper is written, the four-test repro runs with two variants of
the first test:

| Variant | If the three tests after it pass |
|---|---|
| Stay in full screen, and move the pointer to the window's center at the end | The pointer is the cause |
| Leave full screen by key, with the pointer not moved | Full screen is the cause |

The helper then cleans up what the runs name, and this file records that as the cause. When both variants pass, or
neither does, the mechanism is still unknown, and the bug does not close on that.

Other points.

- The `ThemeWidgetControlViewService` process is normal. The kept log of 2026-12-29 has three browser tests with no
  full screen, each with its own such process, and no key timed out there.
- The other two tests that end in full screen both click elsewhere after the green button. Each runs first in the
  repro before the fix. When neither triggers the failure, converting them is for consistency only, and this file
  says so.
- The helper checks the state before it acts. A bare Ctrl-Cmd-F could enter full screen in a window that never did.
  It also copes with a page still in WebKit's own fullscreen and with pick mode still on.
- The helper is an extension of `UnitermUITestCase` in a file of its own, as `UITestWheel.swift` is. Such a file needs
  no entry in `scripts/ui-test-map.txt`.
- A real user who quits in full screen and starts again is not shown to lose keys. No uniterm state would carry it.
  A hand check would settle it: go full screen, quit, start again, and type.
- The size is medium: a helper with a few callers across three or four files.
- The `ShortcutOwnershipUITests` entry in `spec/flaky-tests.md` cites this bug as a lead, and is updated with the
  cause the variants show.

## Runs, 2026-12-31

All ran with `make test-app-select` in the test VM `uniterm-ui`. "The three" are the two `PaneTreeUITests` and the one
`PendingRequestsUITests` test of the repro, in that order. No run reached a process outside the build.

| Run | Tree and first test | Result |
|---|---|---|
| 1 | Unfixed. Panel test | It passed. The first of the three passed, the other two failed |
| 2 | Variant A: stays in full screen, pointer moved to the window's middle | All 4 passed |
| 3 | Leaves by Ctrl-Cmd-F, which did nothing | It failed, still in full screen. The first of the three passed, the other two failed |
| 4 | Variant B: leaves full screen by key, pointer not moved | It passed. The first of the three passed, the other two failed |
| 5 | Unfixed. `testPickModeCoversAFullScreenWindowAndPicksInIt` | All 4 passed |
| 6 | Unfixed. `testTheWindowInNativeFullScreenStillGetsThePageBack` | All 4 passed |
| 7 | Fixed. Panel test | All 4 passed |
| 8 | Fixed. `PaneInspectorUITests BrowserFullscreenUITests` | All 46 passed |

Run 3 was meant as variant B. Ctrl-Cmd-F is not bound to leaving full screen in the VM, so it is one more run of the
unfixed case. Run 4 bound a key to the menu item with `-NSUserKeyEquivalents`, and the window returned to its old size.

The first of the three passed in runs 1, 3, and 4, unlike the three runs under "Repro". The other two failed every
time the pointer stayed put.

## Cause found

The pointer left resting where the green button was is the cause. Moving it, with the window still in full screen, let
all the later tests pass. Leaving full screen, with the pointer not moved, did not.

How a resting pointer takes the next app's keys is still not confirmed. The tiling-menu hypothesis above was not checked.

## Fix

`enterFullScreen`, in `UITests/UITestFullScreen.swift`, is how the three tests now enter full screen. It registers a
teardown block that moves the pointer to the window's middle. The block leaves the window in full screen, since that was
shown to do no harm. A pointer move is safe whatever state the test ended in, pick mode or a page in fullscreen included.

The panel test is the only one of the three shown to trigger the failure. The other two passed as triggers before the
change, so converting them is for consistency only.

The change is to tests alone, so a user sees no difference. A real user who goes full screen, quits, starts again, and
types was not checked. CI's shards were not checked either.

