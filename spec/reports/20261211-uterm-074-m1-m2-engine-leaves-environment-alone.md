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

In progress.
