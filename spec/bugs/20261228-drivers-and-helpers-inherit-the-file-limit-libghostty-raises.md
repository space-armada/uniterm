# Drivers and helpers inherit the open file limit that libghostty raises

**Status:** open
**Purpose:** uniterm starts a driver or a helper with a process state it states. `ExecTransport.spawn` gives "exactly
`environment`" (`ExecTransport.swift:106-107`) and resets signals. `CLAUDE.md` "Applet Attributes" asks that implicit
inheritance be raised with the user as an explicit decision. The helper's limit is meant to hold hundreds of watches
(`LookupFileLimit.swift:3-4`)
**Reach:** every launch of the app. `UnitermMain.main` starts libghostty (`App/Main.swift:11`) before anything can spawn,
so every exec driver a user runs (`ExecDriverChannel.swift:319`) and every helper gets the raised limit. The false
comment is met by anyone who changes the lookup helper's limit. No program is known to be harmed
**Estimate:** small; one open design decision, which limit a driver and a helper get

## Observed

libghostty raises uniterm's limit on open files when it starts. By the code, every program uniterm starts inherits the
raised limit, except a terminal's own, which libghostty gives the old limit back. That covers the exec drivers in
`Packages/UnitermKit/Sources/ExecDriver/ExecTransport.swift` and the helpers in
`Packages/UnitermKit/Sources/HelperHost/HelperProcess.swift`.

The doc comment in `Packages/UnitermKit/Sources/LookupServing/LookupFileLimit.swift` says that a helper starts at 256 and
that only the helper's limit is raised. By the same trace, neither is true.

## Is it a bug?

`CLAUDE.md` asks that hidden state flow out of a library be raised with the user as an explicit decision. A driver that
closes or walks every possible descriptor up to its limit is slow with a very high one. Nobody has seen that here.

## Options

1. Give drivers the limit uniterm itself was started with, as terminal programs get, and correct the comment.
2. Keep the raised limit for drivers and helpers, and say so in the comment and in the scripting doc.

## Triage 2026-12-30

Still present, by trace. The app itself was not run, and its own limit was not read.

- At the pinned Ghostty commit, `src/global.zig:181` raises the limit at start, through `fixMaxFiles` in
  `src/os/file.zig:14-51`. `src/Command.zig:221` restores it for a terminal child. No patch in
  `ThirdParty/ghostty-patches` removes either. The raise itself was measured in a package test on 2026-12-29. See
  `20261225-about-a-hundred-viewer-tabs-can-use-up-the-open-file-limit.md`.
- Neither `ExecTransport.spawn` nor `HelperProcess.spawn` sets a limit, and the only `setrlimit` in uniterm's Swift is
  `LookupFileLimit.raise`. A Python probe on this Mac raised its soft limit to 20000, and a `posix_spawn`ed shell
  printed 20000. No commit since the filing changes any of this.
- The child guard is started the same way (`ChildGuardClient.swift:384`), so it inherits the limit too.
- `UTERM-090-live-reload-in-every-viewer.md:150-152` says the lookup helpers "raise their own limit". By this trace
  they already hold the raised one when they start.

No decision is recorded. No Decision Log entry under `spec/proposals/` and no ADR says which limit a driver or a helper
gets, and no test asserts it. `testAHelperStartedWithALowLimitHoldsHundredsOfWatches`
(`LookupHelperSandboxTests.swift:214-243`) pins only that a lookup helper started at 256 raises its own limit.

The comment in `LookupFileLimit.swift:3-7` is wrong under either option, and correcting it needs no decision unless the
helpers' limit changes.

`posix_spawn` has no attribute for a resource limit, so option 1 also needs a way to set it. Lowering the app's own
limit around a spawn is unsafe, since other threads open files meanwhile. A launcher that sets the limit and then execs
the driver keeps the pid.

Recommendation, not a decision: option 1 for drivers only, through such a launcher, with the limit read in
`UnitermMain.main` before libghostty starts. A driver is the user's program, and then gets what it gets in a terminal,
whatever a later Ghostty does. Helpers are uniterm's own and keep the raised limit.
