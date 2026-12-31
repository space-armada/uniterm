# Reveal Latest Download can hang uniterm when the download's drive stops answering

**Status:** accepted 2026-12-31. The fix is chosen under "Decided 2026-12-31" and is not built.
**Estimate:** small to medium; open design decision: what the user sees while the drive has not answered, or when the
file could not be checked. A second reading on 2026-12-30 added two: whether a late answer may still bring Finder
forward, and where the notice shows, which may raise the size. See "Critique 2026-12-30"
**Purpose:** Reveal Latest Download shows the newest finished download in Finder, and says when that file was moved or
deleted, per `spec/proposals/UTERM-005-browser-applet.md` "Downloads" (line 270) and its M6 text (lines 1029-1031).
**Reach:** a user whose `~/Downloads` is a link to a network share or another drive, or who links it elsewhere after a
download, runs Reveal Latest Download while that drive does not answer. Traced, not run.

## Observed

The user runs Reveal Latest Download, from the Browser menu or the palette. The finished file's path leads to a drive
that has stopped answering. uniterm stops responding until the call returns.

## Cause

`revealLatestDownload` in `Packages/UnitermKit/Sources/BrowserApplet/BrowserApplet.swift` (line 1889) calls
`FileManager.default.fileExists` on the main thread. The call follows links. The path is the downloads folder plus the
file's name, so a `~/Downloads` that is a link leads the call to the link's drive.

## Who hits it

The downloads folder is the system's `~/Downloads`, and no setting changes it (`BrowserServices.swift`, `live`). The
file's drive must first take the finished download, or `~/Downloads` must be linked elsewhere after it. The drive must
then stop answering. This is rare.

A download to a Mac's SMB share can now finish. UTERM-087 M1 read that a free name fails there with `ENOTSUP`
(`spec/proposals/UTERM-087-file-explorer-applet.md`, line 797). Since "Keep a download on a volume with no exclusive
rename", `DownloadFiles.finish` answers that error with a name that has a random part. See
[A download to an ExFAT drive cannot finish](20261224-a-download-to-an-exfat-drive-cannot-finish.md).
No download to any network share has been run. NFS shares and other SMB servers have not been probed.

## Is it a bug?

Yes. P1 of `spec/adr/ADR-08-ui-responsiveness.md` (line 14) says the main thread never waits on work whose duration
uniterm does not bound. C1 (line 20) allows a wait only with a named bound, and nothing bounds this one.

The case against: the check is there to say that a file was moved or deleted, it usually answers at once, and the way
in is narrow. That makes it rare, not intended. No contract allows the wait.

## Repro

Traced through the code, on 2026-12-29. A stuck drive was not run. The two package tests of the command passed in the
test VM. They cover a present file and a removed one, on the local disk.

Not checked: whether `NSWorkspace.activateFileViewerSelecting`, which runs next on the main thread, reads the file
itself. If it does, a drive that stops between the check and the reveal can still hold uniterm.

## Decisions already recorded

No ADR or Decision Log entry found names this reveal or what it shows while a drive has not answered.

- `spec/proposals/UTERM-089-folder-and-file-lookups-run-in-a-helper-uniterm-can-end.md`, "The helper does every folder
  and file lookup" (lines 168-175, decided by the user, 2026-12-24). It names listings, folder checks and watches, drag
  checks, and the lookup before a file opens. It does not name a reveal.
- The same file, "A lookup that could not be done says so, and nothing guesses" (lines 285-296, user, 2026-12-25). It
  names messages for terminals, the explorer, and a file open. It gives no words for a reveal.
- The same file, "A file open that waits shows a notice with Cancel" (lines 298-307, user, 2026-12-25). It covers opens.
- `Packages/UnitermKit/Tests/BrowserAppletTests/BrowserDownloadTests.swift`
  `testRevealLatestDownloadShowsTheNewestFileAndExplainsAMovedOne` (lines 394-431) asserts that the reveal or the
  "moved or deleted" warning has happened as soon as the command returns. A fix that asks the helper has to change it
  to wait.

## Fix

Ask for the file through the lookup helper, as UTERM-089 "The helper does every folder and file lookup" does. It is
built, so the fix does not wait for UTERM-091. A check on another thread of uniterm would free the main thread, but it
would leave a call that may be stuck inside the process.

UTERM-091 does not name this check. Its list in "Every file call of uniterm's own moves" has a download's folder,
leftover files, and rename, and it leaves lookups to the lookup helper.

The open decision is what the user sees. An open that waits shows a notice with Cancel, after a short wait
(UTERM-089 "A file open that waits shows a notice with Cancel"). A reveal could do the same, with its own words and a
message for a file that could not be checked. It could instead stay silent until the drive answers, and Finder would
then come forward long after the command.

Recommended, not decided: the notice with Cancel after a short wait, and a message with a way to try again when the
file could not be checked. It follows the two UTERM-089 decisions above. Its words are new and need the user.

The lookup to use is the helper's `info` request (`LookupWire/LookupAppMessage.swift`, line 7). `DirectoryResolver`
answers only whether a path is a folder, so it cannot tell a present file from a missing one.

A fix touches `BrowserApplet.swift`, `BrowserServices.swift`, `Package.swift`, the wiring in `App/AppDelegate.swift`,
and `BrowserDownloadTests.swift`.

## Critique 2026-12-30

A second reading upheld the report, by reading the code. Nothing was run.

A stronger contract than the triage cites: `spec/proposals/UTERM-005-browser-applet.md`, lines 258-259, says of
downloads, "Every file operation runs off the main thread, since the folder can be on a network or iCloud volume."
`BrowserDownloads.swift`, line 27, repeats it. So the check breaks the feature's own rule as well as ADR-08 P1. No doc,
ADR, or test allows the wait. The test at lines 394-431 of `BrowserDownloadTests.swift` covers a local disk only.

The reach does not depend on SMB. `DownloadFiles.finish` answers the system's Downloads folder and the name, with links
not resolved, so a linked `~/Downloads` leads the check to its drive, and an external APFS drive takes the ordinary
rename. One limit the `Reach:` line leaves out: `latest` lives in memory for a pane, so the download has to have
finished in that same pane since it opened.

Two design calls the triage above leaves out:

- Whether a late answer may still bring Finder forward once the user has moved on. A notice with Cancel does not settle
  it. `docs/interface-guidelines.md`, line 86, has a late file take focus only when the user has not moved on, which
  points to not raising Finder then.
- Where the notice shows. The banner with Cancel is WindowKit's `OpenWaitBanner`, which only `RoutedOpener` feeds, and
  `BrowserApplet` does not depend on WindowKit. AppletKit's `NoticeBar` takes one button and is documented for
  something that went wrong. Reusing the banner likely needs a new route through the host, which could take the fix
  past a medium one.

`docs/interface-guidelines.md` covers the neighboring cases and names no reveal: lines 78-82 give the banner after half
a second with Cancel, Try Again, and Dismiss, and line 68 gives `NoticeBar` for a failure with a button. They support
the recommendation above.

Two parts have one answer: the helper's `info` request, passed in through `BrowserServices`, since `AppDelegate`
already holds the pool; and withdrawing the lookup when the pane closes.

Not checked, and to settle before the fix is called complete: whether `activateFileViewerSelecting`, at line 22 of
`BrowserServices.swift`, itself waits on a dead drive. When it does, moving the check leaves a smaller freeze.

## Decided 2026-12-31

The user answered on 2026-12-31: while the check waits, a notice with Cancel shows after half a second, as for a
waiting file open. A file that could not be checked gets a message with Try Again. A late answer does not bring Finder
forward once the user has moved on.

Still to settle when it is built: how the browser applet reaches the window's waiting notice, and whether the call that
reveals the file in Finder itself waits on a dead drive.
