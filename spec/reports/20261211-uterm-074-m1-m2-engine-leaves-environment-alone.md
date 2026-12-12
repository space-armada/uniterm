# Work-queue run: UTERM-074 M1-M2, the terminal engine leaves the app's environment alone

Fourth row of the run that began 2026-12-11. The run state and the held row are in
[the first row's report](20261211-uterm-071-m1-m3-layout-file-keeps-what-it-cannot-read.md).

Row base: "Mark the Open With unreadable choices work implemented".

## Plan for the row

- **M1**: a new libghostty patch. A surface can be given a base environment for its child. libghostty's one-time start
  takes the resources directory and the scrub list, and copies the environment into memory it owns.
- **M2**: the engine, the app, and the tests stop editing the process environment. A check script forbids `setenv`,
  `unsetenv`, and `putenv`.

Check scope: `make fmt`, `make lint`, `make check`, and the full `make test-package` for each milestone. M1 also runs
`make ghostty` and `make ghostty-offline-check`, since the patch set changes. M2 runs the full package suite three
times, as its check asks, and the UI classes `TerminalUITests` and `MapViewerUITests`.

## Facts that changed since the proposal was written

- The patch is the eighth. "Scroll without writing" landed as `007` after the proposal's review, which says seventh.
- On 2026-12-10 the user decided, in the bug file `20261208-new-tab-and-restored-tab-can-run-different-shells.md`,
  that uniterm picks the shell for new and restored tabs through one function. That is newer than this proposal's two
  shell decisions, so M2 updates them to it.

## Awaiting the user's ruling

- **The patch is the eighth.** The user's decision "How the engine shapes the environment its children see" says
  "a seventh libghostty patch". Its text stands, with a pending override under it.
- **M1 ships one engine change.** On 2026-12-08 the user chose to keep the engine, app, and test work in M2. M1 makes
  the engine hand every session a snapshot of the process environment as its base. Without it, existing tests fail
  once libghostty owns its copy, since a test's later `setenv` no longer reaches a shell. M2 replaces it with the
  filtered snapshot. It is logged as an override pending.

## M1: libghostty takes a child's base environment and owns its copy

Commit: "Let libghostty take a child's base environment and keep its own copy of the process's".

The eighth patch, `008-child-base-environment.patch`, changes `include/ghostty.h`, `src/global.zig`,
`src/main_c.zig`, and `src/apprt/embedded.zig`.

- A surface can carry a base environment. libghostty uses it where it read its own copy of the process, and still
  applies its own removals, its `TERM` handling, and shell integration. The surface's own variables go on last.
- A new start entry, `ghostty_init_with_options`, takes the resources directory and a scrub list of names and
  prefixes. The given directory wins over an inherited `GHOSTTY_RESOURCES_DIR`. `ghostty_init` stays as a wrapper.
- libghostty copies the environment into memory it owns, before anything reads it and again after its locale step.
  A later `setenv` or `unsetenv` can leave its view stale, and never unsafe.

On the Swift side, `GhosttyGlobal` gained a start that takes those options, and a surface takes a base. Until M2, the
engine hands every session a snapshot of the process environment.

### The crash, reproduced

The proposal traced the test crash from source and had not run it. A probe now has. On the build with seven patches,
it started an engine and a shell, removed a variable that was present at launch, and started a second engine. The
process died as the second engine loaded its config, with exit status 1 and a libghostty crash report. With the patch
the probe passes.

### How the checks run

libghostty starts once per process, so each check is a probe in its own `xctest` process. The tests in
`GhosttyStartTests` start the probes, each with an environment the test sets. A probe crash shows only as an exit
status and output, and never ends the suite. In any other run the probe class skips. Each probe runs with its state
and home folders pointed into its own temp folder, so it writes no crash report into the user's folders.

### Checks

- `make ghostty`: pass. Patches 001 to 008 apply, also on a fresh extract of the pinned source.
- `make ghostty-offline-check`: pass, 143 s.
- `make fmt`, `make lint`, `make check`, `xcodebuild build-for-testing`: pass.
- `caffeinate -dimsu make test-package`, the full suite, after the last edit: pass, 7,051 tests, 1,013 s.
- **Not run: `TerminalUITests`.** It joined the scope because M1 changes app code. The daemon guard exited 3, naming
  the same ten apps as in the first row's report.

Scope: the plan's list, widened by `TerminalUITests` for the interim snapshot.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- The patch is named `008-child-base-environment.patch`.
- A new entry point takes the options, and the old one stays, so existing callers keep working.
- A base is marked by a flag, so an empty base is valid. A base name that is empty or holds `=` is skipped with a
  warning.
- The checks run in a process the test starts, not in a Makefile pass. A Makefile pass would not run under
  `make test-package-select`.
- The interim snapshot, above.

### What libghostty still reads from the process

The As built block lists every read. Two matter for M2:

- Two C libraries inside libghostty call `getenv` on the process, so the scrub list cannot filter them. The crash
  reporter reads `SENTRY_DSN`, `SENTRY_DEBUG`, `SENTRY_RELEASE`, and `SENTRY_ENVIRONMENT` at every start. The
  translation code reads `LANGUAGE` and `OUTPUT_CHARSET`, and uniterm does not call it today.
- `ProcessInfo.processInfo.environment` turns each byte that is not valid UTF-8 into U+FFFD. `getenv` returns the
  exact bytes. So a snapshot built through Foundation changes such a value, where libghostty's own copy does not.

### Review

- No blocking correctness finding in the patch. The reviewer applied all eight patches to the pinned source with no
  offset or fuzz, and checked ownership, lifetimes, the C layout, and the scrub filter.
- Fixed: the As built list missed the two C libraries' reads, and two comments said libghostty reads only its copy.
- Fixed: two probes at 60 s each could reach the 120 s limit for one test, so a hung start would have ended the whole
  test process. Each test now has one deadline of 80 s, and a probe's own waits total 30 s or less. The parent waits
  on a termination handler, not a sleep loop.
- Fixed: the As built sentence on running out of memory. Copying the base into the surface fails the surface. Only
  the later clone falls back to libghostty's own copy.
- Fixed: the decision text still said the crash was not yet run as a probe.
- Fixed: dense header comments in the patch.
- ADR check: no conflict, no deviation, no candidate.
- Reviewer notes carried to M2: a late start with different options returns the first result silently, and should
  fail loudly. The engine's base switch exists only for tests.

### Bugs found

- Filed: `spec/bugs/20261211-a-failed-async-terminal-test-ends-the-whole-test-run.md`. A failed async test in the
  terminal integration class ends `xctest` with status 75 and no summary.
- The three bug files on the scrubbed-environment test crash say the cause was not yet run. M2 closes them.

### Left for the user

- Two crash reports from the runs on the seven-patch build, written before the probes moved their state folder:
  `~/.local/state/ghostty/crash/f09b1cdb-7fdd-418a-5f21-66ba64f3028d.ghosttycrash` and
  `~/.local/state/ghostty/crash/63f80b61-efd2-4a64-e7dd-1db59a679727.ghosttycrash`.
- The folder `ghostty-332b2aefc6e72d363aa93ab6ecfc86eeeeb5ed28` in the repository root holds an older pin's source.
  It is ignored by git and is not what the build uses.

## M2: the engine leaves the process environment alone

Commit: "Stop editing the app's own environment, and give each shell a filtered copy".

`main` now starts libghostty first, before any AppKit object exists, with the resources directory and the scrub list.
It then takes a snapshot of the environment from libc's `environ`, with each value's exact bytes. The engine is given
the start result and that base. It filters the base once by the scrub list and hands it to each surface. The engine no
longer starts libghostty, and no app or package code calls `setenv`, `unsetenv`, or `putenv`.

- The scrub is now a pure filter over the base. `scrubProcess()` is gone.
- `GHOSTTY_BIN_DIR`, `PATH`, and a launch's own values stay per-surface variables, applied last. `PATH` comes from
  the base, read as text.
- The shell pick reads the filtered base. An optional shell given to the engine replaces it, for new shells and
  replay alike. Tests give zsh.
- A second start with other options throws. So does a start after something else started libghostty.
- `main` reads the `UNITERM_` debug variables without removing them. `UNITERM_PLACE_NAMES=off` now works in a debug
  build, through a small package function with a test.
- Six test classes stopped editing the process environment. They give the engine a base and a shell through one
  shared test entry, `TestTerminal`.
- `scripts/check-no-setenv.sh` fails on the three calls in code linked into the app or the package test process. It
  leaves out the vendored Janet files and executable targets, and allows two calls, each pinned to its file: the
  `uniterm` command's loader scrub and M1's probe. `make check` runs it with its self-test.

### How the milestone was built

A first implementer wrote most of it and then waited 35 minutes on a cg approval prompt. It had run the new script
directly, and cg has no rule for it. The coordinator stopped it and started a second implementer on the work in the
tree, with a brief that runs the script only through `make`. The second one verified the draft against each check and
finished it. The first brief should have said that a new script runs only through its Makefile target.

### Checks

- `make fmt`, `make lint`, `make check` with the new target, `xcodebuild build-for-testing`: pass.
- `caffeinate -dimsu make test-package`, three full runs in a row on one tree: 7,066 tests each, no failure, 1,027 s,
  1,022 s, and 1,022 s. No run showed a "local hostname" failure. Three clean runs do not prove an intermittent
  failure gone.
- After those runs, the review's fixes touched comments, one test's failure message, the check script, and the
  proposal. The four touched test classes, `make check`, and the test build passed on the final tree. The full suite
  did not run again.
- **Not run: `TerminalUITests`, `MapViewerUITests`, `TabsUITests`, `ReplUITests`.** The daemon guard exited 3, naming
  the same ten apps as in the first row's report. This milestone changes the app's launch path, so these matter more
  than the other rows' UI classes. No test drives the launch failure alert, and the wiring of
  `UNITERM_PLACE_NAMES` from `main` to the map rests on `MapViewerUITests`.

Scope: the plan's list. `TabsUITests` and `ReplUITests` joined the UI classes, since both run shells.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- The snapshot keeps exact bytes, read from `environ`. `PATH` is the one exception: the engine reads it as text and
  sets it per surface, so a `PATH` that is not valid UTF-8 would reach a shell changed.
- The start entry takes only the resources directory. The scrub list is fixed inside it.
- The given-shell test's second shell is a script that notes it ran, not `/bin/bash`. A real bash login shell would
  read the developer's dotfiles.
- "Who picks the shell a new terminal runs" now states the user's decision of 2026-12-10, from the bug file "A new
  tab and a restored tab can run different shells", in the user's words from that file. The 2026-12-08 choice moved
  to the options not taken. The function's name, the filtered base, and the engine's optional shell are mechanism,
  and sit in the run-decided decision beside it.

### Review

- No correctness or security defect. The reviewer traced every place the app starts a child: terminal sessions and
  the REPL, the media helpers, the child guard, exec drivers, `NSWorkspace` opens, and libghostty's link opener. No
  scrubbed variable reaches a child it could not reach before. The ADR check agrees, against ADR-10.
- A debug-only side effect: the `UNITERM_` helper overrides, such as `UNITERM_IMAGE_HELPER`, work again in debug
  builds. The old launch scrub removed them before anything read them. Release builds never read them.
- Fixed: the shell decision used the marker for a frozen proposal, and its log entry named the function as if the
  user had. It is rewritten as above.
- Fixed: the decision on exact bytes did not name the `PATH` exception, and M2's shell check did not say which part
  uses a script.
- Fixed: a comment claimed libghostty's locale edits happen before any other thread can read the environment.
  libghostty's own crash reporter thread may. The comment now claims only that no uniterm or AppKit thread exists.
- Fixed: a test printed every environment value on failure. It prints names only now.
- Fixed: the check script's string stripper misread an interpolation with an escaped quote inside, and could miss a
  call on that line. A scanner that tracks nesting replaced it, and the new self-test cases failed before the fix.
  The vendored list gained `CJanet/Unbuilt/shell.c`.
- ADR check: no conflict, no deviation. No candidate: the 2026-12-08 review already ruled that "uniterm never edits
  its process environment" does not earn an ADR.
- Reviewer notes, not acted on: the launch-source branch of the shell pick is unreachable in the app now, as a
  faithful copy of libghostty's rule. `UNITERM_REPL_TRACE_SIGINT` is read in release builds, as before this change.

### Bug files

- Closed as fixed, each checked against its own repro: `20261127-terminal-test-exits-silently-under-make-select`,
  `20261129-scrubbed-environment-test-crashes-with-an-extra-variable`,
  `20261205-environment-test-crashes-ghostty-under-make`.
- Closed: `20261127-terminal-engine-changes-the-apps-own-environment`. Its "local hostname" failure showed in none of
  the three runs, which is the mitigation the proposal's risk states. The file says the cause stays unexplained.
- Noted, status unchanged: `20261206-repl-shows-os-log-errors-before-its-prompt`. Its fix still holds through the
  filter, by a package test. `ReplUITests` did not run.

## Row review

Commit: "Scan every file to its end in the environment check, and correct comments on the scrub".

The design holds together. The scrub list is one list enforced in two places, libghostty's start and the engine's
filter, and both match exact names and case-sensitive prefixes. libghostty's own copy is scrubbed too, so its
fallback paths are already filtered. M1's interim code is gone. The reviewer read the launch path end to end and
found nothing a package test would miss by reading, and no UI test that relied on the old scrub.

- Fixed, confirmed: `scripts/check-no-setenv.sh` read a one-line raw string that starts with `#"""` as a multi-line
  opener. `BrowserHostilePageTests.swift` holds one, so the script stopped scanning that file partway and would have
  missed a call after it. A triple quote now opens a multi-line string only when nothing follows it on its line. A
  file that ends inside a string, an interpolation, or a block comment now fails the check, naming the file. Block
  comments nest only in Swift, and C files get C's string rule. The new self-test cases failed before the fix.
- Fixed: two test classes this row added set `continueAfterFailure = false` on async tests, the pattern in the bug
  this row filed. The setting is gone from both.
- Fixed: four comments outside the row's diff still said the process is scrubbed. One gave that as the reason the
  script command installer cannot read the real `PATH`. The real reason is that an app started from Finder gets
  launchd's minimal `PATH`.
- Fixed: one sentence the run had added under the user's shell decision, about the copy drifting, is removed. The
  Risks section carries it.
- Recorded: M2 replaced M1's interim snapshot in the same row, so no engine change ships with M1 alone. The entry
  that asked the user about it is moot, and stays as written.
- ADR check: no conflict, no deviation.

Checks: `make fmt`, `make lint`, `make check`, `xcodebuild build-for-testing`, and `ChildEnvironmentTests`,
`TerminalEngineStartTests`, `GhosttyStartTests`, `ReplAppletTests` pass, 50 tests. The fixes change a script, test
setup, comments, and the proposal, so the full package suite did not run again.

Reviewer notes, not acted on:

- No test starts libghostty before the application object exists, since every probe touches it first. Only a UI run
  exercises the app's real start order.
- The "local hostname" failure is tracked nowhere now. Its bug is closed, and `spec/flaky-tests.md` has no entry. It
  was never seen in CI.
- `TerminalFrameCaptureTests`, `SurfaceCreationFileCallTests`, and `SessionLeaderSignalTests` still set
  `continueAfterFailure = false`. The filed bug covers that pattern.

## Left to the user for this row

- Run `TerminalUITests`, `MapViewerUITests`, `TabsUITests`, and `ReplUITests` once the apps the daemon guard names
  are reopened. This row changes the launch path.
- Answer the pending override on "How the engine shapes the environment its children see": the patch is the eighth.
