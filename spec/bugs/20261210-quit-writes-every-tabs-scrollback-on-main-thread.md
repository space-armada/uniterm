# Quitting writes every shell tab's scrollback on the main thread

**Status:** open
**Validation:** not confirmed. Traced through the code on 2026-12-10. No run timed a quit, and no test shows the wait.
**Found:** 2026-12-10, by the critic that checked the fix for
`20261207-terminal-restore-reads-scrollback-files-on-main-thread.md`

## Observed

A quit saves the scrollback of every shell tab of every terminal pane before the app exits. The save runs on the main
thread. Each tab's text is as large as what the terminal held, so the quit takes longer with more tabs and with more
text in each. The app cannot draw or answer the user during that time.

This is the write side of the restore read that was fixed on 2026-12-10. The restore now reads off the main thread.
The quit still writes on it.

## Cause

`TerminalApplet.willQuit()` in `Packages/UnitermKit/Sources/TerminalApplet/TerminalApplet.swift`, near line 880, loops
over the tabs. For each one it reads the session's whole scrollback and calls `ScrollbackStore.write`.

`ScrollbackStore.write` in `ScrollbackStore.swift`, near line 19, does this for each tab:

- It creates the folder and sets its permissions.
- It calls `removeStaleFiles()`, which lists the folder.
- It writes the whole text with `Data.write(to:options: .atomic)`.
- It sets the file's permissions.

ADR-08's Decision says "The main thread may do local work whose duration uniterm bounds, such as a write of a known,
small size." This write's size is neither known nor small.

Two points are not checked.

- No cap on a tab's scrollback was found in uniterm. libghostty's scrollback limit may bound the text. Whether it does,
  and at what size, was not read.
- No recorded decision was found that accepts a wait at quit. `saveForQuit` already waits on the layout write on the
  main thread, so a wait at quit may be intended. ADR-08's rationale speaks of a user who "cannot type, close, or
  cancel", and a user who has quit asked for none of those.

## Repro

Not run.

1. Open a terminal pane with many shell tabs, and fill each tab's scrollback.
2. Quit, and sample the main thread.
3. Expected: the main thread does no write whose size uniterm does not bound.
4. Actual, by the code: the sample shows `ScrollbackStore.write` under `willQuit`, once for each tab.

## Fix

Not settled. Each option needs a design call.

- **Write off the main thread, and wait for it with a bound.** The quit hands the texts to a worker and waits up to a
  stated time. A write that misses the bound loses that tab's scrollback. The call is the bound, and what the user
  sees when it is missed.
- **Bound the text.** Cap what a tab saves at a known size, so the write meets ADR-08 as it stands. The call is the
  size, and which end of the scrollback is kept.
- **Record that a quit may wait.** Amend ADR-08, or note a deviation, to say the quit path may block on local writes.
  This rewrites the contract instead of meeting it, and only the user decides it.

Reading the session's scrollback text must stay on the main thread in every option, since the terminal surface is
owned there. Whether that read is itself bounded depends on the same unchecked scrollback limit.

The repeated `removeStaleFiles()` call is a smaller cost. One call for each quit would do, in place of one for each
tab.
