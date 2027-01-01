# Reveal Latest Download can hang uniterm when the download's drive stops answering

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31. See "Fix note 2026-12-31".
**Estimate:** medium. Open design decisions: the route from the applet to the window's notice, what a late answer
does once the user has moved on, the notice's words for a reveal, and what to do if the reveal call itself waits. See
"Triage 2026-12-31"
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

## Triage 2026-12-31

The check in `revealLatestDownload` is unchanged. The package test run for `testRevealLatestDownload` passed in the
test VM: one test, on the local disk. No stuck drive was run, so the freeze stays traced.

The decision above settles that a notice with Cancel shows after half a second, that an unchecked file gets Try Again,
and that a late answer does not bring Finder forward once the user has moved on. These stay open.

1. **How the reveal reaches the window's notice.** The banner, the half-second wait, the drive's name, Cancel, Try
   Again, and the record of whether the user moved on are all in WindowKit (`RoutedOpener+Wait.swift`, `OpenWaits`,
   `OpenWaitBanner`). `BrowserApplet` does not depend on WindowKit.
   - Recommended: the applet asks its host to reveal a file. `AppletHost` gets one required method, and the window does
     the `info` lookup, the wait, the moved-on check, and the reveal. A later applet that reveals a file gets the same
     behavior.
   - The applet does the lookup, and `AppletHost` gets a general route that starts, ends, and fails a wait. The applet
     must then also be told whether the user moved on, so each caller can get that wrong.
   - A notice in the browser pane instead. It does not follow "as for a waiting file open", and the pane has no record
     of whether the user moved on.
2. **What a late answer does once the user has moved on.** The file was found, and Finder is not brought forward.
   - Recommended: the banner holds the file with a "Show in Finder" button and a Dismiss, as a late Open With chooser
     waits behind a button (`docs/interface-guidelines.md`, "A late file's Open With chooser").
   - Drop the reveal silently. The user cannot tell whether the command did anything.
   - A status message only. The user has to run the command again.
3. **Words.** `OpenWaits.waitingText` says "Still opening" and `readyText` says "is ready to open". Both are wrong for
   a reveal, and the banner counts its files together with files that wait to open. Its "could not be checked" line
   fits as it is. The new words need the user, and so does whether a reveal shares a row with opens.
4. **If `activateFileViewerSelecting` waits on a dead drive.** Not checked. Settle it first when the fix is built, such
   as by tracing in a VM whether the call reads the file on the calling thread. When it does wait, the helper's lookup
   does not finish the fix, and what replaces the call is a further decision.

Also for the build: guideline "The user has moved on" counts keys and keyboard focus. Whether a switch to another app
with no key press counts was not checked.

A fix touches `AppletKit/Applet.swift` and every `AppletHost` implementer, `WindowKit/PaneStatusHost.swift`,
`RoutedOpener+Wait.swift`, `OpenWaits.swift`, `OpenWaitBanner.swift`, `BrowserApplet.swift`, `BrowserDownloadTests.swift`,
tests of the window's wait, and `docs/interface-guidelines.md`. With the recommended route, the lookup lives in the
window, so `BrowserServices.swift`, `Package.swift`, and `App/AppDelegate.swift` may not change for it.

## Critique 2026-12-31

A second reading of the code and the specs upheld the report. It ran nothing, and the freeze is still traced, not
seen. The four open decisions in "Triage 2026-12-31" stand. It added these.

- Reach, two limits the line leaves out. The latest download is kept in memory, so it must have finished in that pane
  since the pane opened. `~/Downloads` carries a "deny delete" access list, so replacing it with a link takes a
  deliberate step. Neither makes the bug unreachable.
- A missed decision: whether switching to another app counts as moving on. `isUntouched`, in
  `WindowKit/RoutedOpener+Wait.swift`, compares the window that was last key in uniterm, the focused pane, the first
  responder, and the time since a key press. That window stays the same when uniterm loses focus. So a user who runs
  the command and clicks into another app, with no key press, gets Finder brought forward over that app when the
  drive answers, against the 2026-12-31 answer. The critique's recommendation is that a late reveal also requires
  uniterm to be the active app. Open with it: whether that goes into the shared check, which changes waiting opens
  too, or into the reveal alone.
- Whether `activateFileViewerSelecting` itself waits on a dead drive comes first, not last. If it does, the lookup
  only narrows the freeze, and what replaces the call could change which side owns the reveal. A trace in the VM
  settles it and needs no answer from the user.
- A lookup can also be refused, which is neither present, missing, nor unchecked. Today any failure says "moved or
  deleted", a permission error included. Only `ENOENT`, `ENOTDIR`, and `ELOOP` mean missing, as
  `HelperFileLooker.refusal` already tells them apart. What the others show belongs with the banner's words.
- Under the first route the window owns the banner, so a row with Try Again or Show in Finder can outlive the pane.
  Whether such a row leaves with the pane is part of that route.
- The banner's words. Its accessibility label is fixed as "Opening files". Cancel cancels every waiting row, so a
  reveal that shares the row with waiting opens is cancelled with them.
- For whoever builds it: use the pool's lookup with links followed, as `WindowKit/HelperFileLooker.swift`, line 87,
  does. The raw `info` on the wire refuses a link anywhere on the path, so it would fail for the linked
  `~/Downloads` this bug is about. A held lookup answer in a test shows that the command returns before the answer
  comes; no dead drive is needed.
- Size. The recommended route adds a required method to the public `AppletHost` protocol and crosses AppletKit,
  WindowKit, and BrowserApplet, so it may be large by the skill's rule. With several open decisions the outcome is the
  same.

## Decided 2026-12-31, on the route and a late answer

The user answered on 2026-12-31:

- The applet asks its host to reveal a file, through one required method. The window does the check, the wait, the
  moved-on test, and the reveal, with the notice a waiting open uses.
- When the answer comes after the user has moved on, the notice stays with a Show in Finder button and Dismiss.

## Decided 2026-12-31, on a switch to another app

The user answered on 2026-12-31: for a reveal, a switch to another app counts as having moved on. A late reveal comes
forward only while uniterm is still the active app. Otherwise the notice offers Show in Finder. Waiting file opens
keep their rule.

Still open, from "Critique 2026-12-31": the notice's words for a reveal and whether it shares a row with waiting
opens, what a refused lookup shows, whether a row outlives its pane, and what happens if the Finder call itself waits
on a dead drive, which a trace in the VM settles first.

## Decided 2026-12-31, on the notice

The user answered on 2026-12-31:

- A waiting reveal gets its own row, with words that say it is looking for the download, by name. Its Cancel stops
  only the reveal.
- Only a missing file says "moved or deleted". Any other failure of the check says that the download could not be
  checked, with the system's reason, and offers Try Again.
- A notice with Try Again or Show in Finder stays after its browser pane closes, until it is used or dismissed.

One point is left, and it needs no answer unless the trace says yes: whether the Finder call itself waits on a dead
drive. A trace in the VM settles it, and comes first when the fix is built.

## Trace of the Finder call 2026-12-31

The Finder call does wait on the file. Nothing of the fix is built. It waits on the choice of what replaces the call.

Traced in a test VM with macOS 26.6.2, with no share, using a small program that makes the same call.

- `fs_usage`, on a healthy disk image: between the start and the return of
  `NSWorkspace.activateFileViewerSelecting`, the calling thread runs `stat64` once and `getattrlist` twice on the file.
- A library loaded into the program held the first `stat` and the first `getattrlist` of the file for 6 s each. Called
  on the main thread, the reveal returned after 12.1 s. Both stacks go from `activateFileViewerSelectingURLs:` through
  `NSPasteboard writeObjects:` to the held call, on the main thread.
- The delay is injected, not a dead drive. Stopping the disk image's `diskimages-helper` process did not stall reads of
  the volume, so no real stall was produced.
- `NSWorkspace.selectFile(_:inFileViewerRootedAtPath:)` waited the same way. It goes through the same call.
- With the reveal held on a background thread, the main thread read and wrote the general pasteboard, and revealed
  another local file, without delay.
- `/usr/bin/open -R <path>`, started as a process, brought Finder to the front. It exited 1 for a missing file. Whether
  Finder then had the file selected was not checked.

So the lookup alone only narrows the freeze, to a drive that stops between the check and the reveal.

Open, for the user: what replaces the call. The window still owns the reveal under each choice.

- Recommended: run `/usr/bin/open -R` as a process that uniterm can end. No call on the file is made inside uniterm.
- Call `activateFileViewerSelecting` on a background thread. A stuck call stays inside uniterm and cannot be ended.
- Keep the call on the main thread after the check. The freeze stays for a drive that stops in between.

## Decided 2026-12-31, on the Finder call

The user answered on 2026-12-31, after the trace: the reveal runs `/usr/bin/open -R` as a process that uniterm can
end, in place of `activateFileViewerSelecting`. uniterm then makes no call on the file, and a stuck reveal can be
cancelled. Before it is built, two things are checked: that Finder selects the file, and that Finder comes forward as
it does for the AppKit call. No design call is left open.

## Checks of `open -R` 2026-12-31

Both checks passed, so the reveal was built on it. They ran in a test VM with macOS 26.6.2, never on the user's Mac,
and no committed test drives Finder.

A throwaway Swift app made itself the active app, then called either `activateFileViewerSelecting` or
`/usr/bin/open -R -- <path>` as a child process. The app reported the frontmost app before and after. A screenshot
showed what Finder had selected, since Apple events to Finder are not allowed in the VM.

- Selection: Finder selected the file, between two other files, for a plain name, for a name that begins with `-` and
  holds a space and an accented letter, through a linked folder, and with a Finder window already on another file of
  the folder. Through the link, both calls showed the link's target folder.
- Coming forward: the probe app was active and in front before each call. Finder was in front after each call, the
  same for both.
- A missing file: `open` exited 1 and said on stderr that the file does not exist.
- `--`: the man page does not mention it. `open` accepts it. Without it, a relative name that begins with `-` was
  read as an option, and with it the file was revealed. uniterm passes an absolute path, and passes `--` anyway.

uniterm's settings allow starting the process: the app sandbox is off, and the hardened runtime does not restrict it.

## Fix note 2026-12-31

Reveal Latest Download no longer touches the file in the applet. It asks the host, through the new required
`AppletHost` method `applet(_:revealDownload:)`. The window looks for the file through the lookup helpers, with links
followed, and shows it by running `/usr/bin/open -R`.

What a user sees change:

- A look or a reveal that takes more than half a second shows a row in the window's banner,
  `Still looking for the download "<name>".`, with a Cancel that stops only that.
- A file found after the user moved on, or switched to another app, is offered with Show in Finder and Dismiss.
- A drive can stop answering after the look, and hold `open` itself. Once the row shows, a user who moves on or
  switches apps ends that process with `SIGKILL`, and gets the same offer. The window looks every quarter second, and
  ends the process only after two looks in a row, since `open` brings Finder forward a moment before it exits. Ending
  `open` cannot take back a request it already sent to Finder.
- A check that fails for another reason than a missing file says so with the system's reason, and offers Try Again.
  Before, every failure said "moved or deleted".
- When `open` itself fails, the status bar says `Could not show <name>.` followed by what the system said.

Files, under `Packages/UnitermKit/Sources`: `AppletKit/Applet.swift`, `BrowserApplet/BrowserApplet.swift`,
`BrowserApplet/BrowserServices.swift`, `BrowserModel/DownloadName.swift`, `WindowKit/RoutedOpener+Reveal.swift`,
`WindowKit/FinderProcess.swift`, `WindowKit/RoutedOpener.swift`, `WindowKit/OpenWaits.swift`,
`WindowKit/OpenWaitBanner.swift`, `WindowKit/HelperFileLooker.swift`, `WindowKit/PaneStatusHost.swift`, and
`WindowKit/MainWindowController+Links.swift`. Also `App/AppDelegate.swift` and `docs/interface-guidelines.md`.

No stuck drive was run. The tests hold the look and the reveal instead.
