# Download Image in a browser page's context menu may save nothing

**Status:** fixed 2026-12-10
**Validation:** confirmed 2026-12-10 by a UI test that chose the item. See "Confirmed by a UI test".
**Found:** 2026-12-10, while writing hand-check guides
**Triaged:** 2026-12-10 (not reproducible without the running app; see investigation notes)
**Estimate:** medium; the lookup needs an image case, and an image with a `blob:` or `data:` address is a
non-trivial decision. Which of the three fixes to build is the user's call.

## Observed

A right-click on an image in a browser page shows WebKit's **Download Image** item. By the specs, choosing it saves no
file and shows no download segment. This is the flaw Download Linked File had until 2026-11-29.

The two records disagree on how sure this is:

- `spec/proposals/UTERM-005-browser-applet.md:986-987` says Download Image "is WebKit's own and may not reach the
  download delegate, since that route has no public hook. It is unproven."
- The same file's Decision Log entry of 2026-11-29, at line 1769, says "Download Image has the same flaw and is not
  changed." `spec/bugs/20261128-download-linked-file-saves-nothing.md:74` says the same.

No open bug tracked it. The linked-file bug closed as fixed and left this half behind.

## Cause

`BrowserWebView.takeOverDownloadLinkItem` in `Packages/UnitermKit/Sources/BrowserApplet/BrowserWebView.swift:198-216`
looks for one item, `WKMenuItemIdentifierDownloadLinkedFile`. `willOpenMenu` at lines 188-193 rewrites the new-window
items and that one item, and nothing else. Download Image keeps WebKit's own action.

`BrowserTab` adopts a download in three places: the navigation delegate's two hooks at `BrowserTab.swift:1661` and
`:1667`, and its own `downloadLinkedFile` at `:1766`. A download that WebKit starts from its own menu action starts no
navigation and passes none of them. So it gets no delegate and no destination. That is the cause the linked-file bug
proved for its item. It is not proved for this one.

## Repro

Not run.

1. Open a page that shows an image, from a local server.
2. Right-click the image and choose **Download Image**.
3. Expected: the image lands in the browser's downloads folder, with the download segment and a status message.
   Actual, by the specs: no file, no segment, and no message.

A UI test settles it. `BrowserPageUITests/testDownloadLinkedFileSavesThroughTheBrowsersDownloads` is the model. The
same test must read the item's identifier from the running menu, since no file in the repo names it.

## Fix

A design call, once a run confirms the flaw. The options match the linked-file bug's:

- Replace the item with the browser's own Download Image. A script in a client world finds the image under the
  click, and `BrowserTab` starts the download with `WKWebView.startDownload(using:)` and adopts it. The user chose
  this route for Download Linked File on 2026-11-29. `LinkUnderPoint.script` in `BrowserWebView.swift:74-86` matches
  `a[href]` and `area[href]` only, so the lookup needs an image case. The linked-file limits would carry over: an image in a frame of another origin is not found, and the
  download sends no `Referer`. An image with a `blob:` or `data:` address needs its own answer.
- Remove the item from the menu. The user saves an image another way. The menu loses an item users expect.
- Implement the private `_webView:contextMenuDidCreateDownload:` and adopt the download there. The user turned this
  down for the linked file.

Whatever is chosen, UTERM-005 line 986 and line 1769 should end up saying the same thing.

## Investigation Notes

Triaged 2026-12-10 by an unattended run. The run traced the code and ran nothing. The flaw is WebKit's behavior, so only
the running app can confirm it.

- The code matches the Cause section. `willOpenMenu` in `BrowserWebView.swift:188-193` calls `NewTabMenu.rewrite` and
  `takeOverDownloadLinkItem`. The second one matches only `WKMenuItemIdentifierDownloadLinkedFile` at line 199. No
  other item is touched, so Download Image keeps WebKit's action.
- `rg` finds no `startDownload`, `contextMenuDidCreateDownload`, or image identifier in `BrowserApplet` outside
  `BrowserTab.swift:1765`, which is the linked-file route.
- No test or UI test names Download Image. The only menu test is
  `BrowserPopupTests.testTheWebViewRunsTheRewriteWhenItsMenuOpens`, and it covers the new-window items.
- The claim that the item's own download reaches no delegate is still unproved. UTERM-005:986 says so too.
- The item's identifier is a guess. Linked-file used `WKMenuItemIdentifierDownloadLinkedFile`. The image item is
  probably `WKMenuItemIdentifierDownloadImage`, but no file in the repo names it.

A package test could cover the fix once the identifier is known. It would add an item with that identifier to an
`NSMenu`, call `harness.tab.webView.willOpenMenu(menu, with: event)` as the test above does, and assert the item's
target is no longer nil. It fails before the fix, because the item keeps WebKit's own action. A second package test
could load a page with an `img` from a local server into the harness web view and run the lookup script at the image's
point. It fails before the fix, since `LinkUnderPoint.script` returns null for an image outside a link. Neither test
proves that WebKit's own action saves nothing. Only a UI test or a hand run proves that.

To settle it, run the Repro as a UI test modeled on
`BrowserPageUITests/testDownloadLinkedFileSavesThroughTheBrowsersDownloads`. That test also reads the identifier from
the running menu.

## Confirmed by a UI test, 2026-12-10

A UI test served a small SVG from the fixture server, right-clicked it, and chose **Download Image**. The menu showed
the item, and its identifier is `WKMenuItemIdentifierDownloadImage`. No file landed in the test's downloads folder
within 20 seconds, and none in the developer's Downloads folder. The server saw two requests for the image: the
page's own and one more. So WebKit fetched the image again and saved it nowhere.

## Fixed, 2026-12-10

The user chose the linked file's route. The browser takes over the item, reads the image under the click, and starts
the download itself. The lookup script answers with the source an `img` shows.

- `BrowserPageUITests/testDownloadImageSavesThroughTheBrowsersDownloads` failed before the fix, at the missing file,
  and passes now. It checks the file's contents, its quarantine mark, and the status message.
- `BrowserPopupTests/testTheWebViewTakesOverBothDownloadItemsWhenItsMenuOpens` pins the takeover of both items.
- `testDownloadLinkedFileSavesThroughTheBrowsersDownloads` still passes on the shared route.

Left open, and filed as `20261210-download-image-of-a-blob-or-data-image-is-untried.md`: an image whose address is
`blob:` or `data:`. The linked file's limits carry over too. An image in a frame of another origin is not found, and
the download sends no `Referer`.
