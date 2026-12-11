# Download Image in a browser page's context menu may save nothing

**Status:** open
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

The probe "Investigation Notes" asks for was written and run. It confirms the bug.

The test serves a small SVG from the fixture server, right-clicks it, and chooses **Download Image**. The menu shows
the item, and its identifier is `WKMenuItemIdentifierDownloadImage`. After the click, no `synthetic-image.svg` lands in
the test's downloads folder within 20 seconds. None lands in the developer's Downloads folder either. The server saw
two requests for the image: the page's own and one more. So WebKit fetched the image again and saved it nowhere. The
run never reached the checks on the status message.

Two earlier runs ended before the menu opened, since XCTest calls a page's image "Not hittable". The test now clicks
the image's center by coordinate.

The test fails, so it is not in the tree. It is the fix's regression test. Apply the patch below with `git apply`,
and run `make test-app-select UI_TESTS=BrowserPageUITests/testDownloadImageSavesThroughTheBrowsersDownloads`. The
fixture server gains an `image/svg+xml` type for names that end in `.svg`.

```diff
diff --git i/UITests/BrowserFixtureServer.swift w/UITests/BrowserFixtureServer.swift
index 4669f845..d215936c 100644
--- i/UITests/BrowserFixtureServer.swift
+++ w/UITests/BrowserFixtureServer.swift
@@ -168,7 +168,9 @@ struct BrowserFixtureServer {
         local $/;
         my $body = <$fh>;
         close $fh;
-        my $type = $name =~ /\.txt$/ ? 'Content-Type: text/plain; charset=utf-8' : $html;
+        my $type = $name =~ /\.txt$/ ? 'Content-Type: text/plain; charset=utf-8'
+          : $name =~ /\.svg$/ ? 'Content-Type: image/svg+xml'
+          : $html;
         return respond($client, '200 OK', [$type], $body);
       }
 
diff --git i/UITests/BrowserPageUITests.swift w/UITests/BrowserPageUITests.swift
index 91129a14..3ba12a97 100644
--- i/UITests/BrowserPageUITests.swift
+++ w/UITests/BrowserPageUITests.swift
@@ -50,6 +50,16 @@ final class BrowserPageUITests: UnitermUITestCase {
   private static let linkedFile =
     "This is a synthetic text file for the Download Linked File hand check.\n"
 
+  private static let imagePage = """
+    <!doctype html><title>Image</title>
+    <p><img src="/synthetic-image.svg" alt="A synthetic image" width="80" height="60"></p>
+    """
+
+  private static let image = """
+    <svg xmlns="http://www.w3.org/2000/svg" width="80" height="60">\
+    <rect width="80" height="60" fill="#2a6fdb"/></svg>
+    """
+
   private static let stop = """
     <!doctype html><title>Stop fixture</title><p>Stop fixture</p>
     """
@@ -407,6 +417,55 @@ final class BrowserPageUITests: UnitermUITestCase {
       server.waitForRequest("GET /linked-file.txt", count: 2), "the new tab never loaded the file")
   }
 
+  /// Catches a Download Image item that saves nothing, or saves outside the browser's download
+  /// handling. A real right-click on an image opens the web view's menu, and the item's download
+  /// lands in the test's downloads folder with a quarantine mark and a status message.
+  ///
+  /// When the file never lands in the test's folder, WebKit may have saved it to the developer's
+  /// Downloads folder. The failure says so. It cannot prove anything about an image with a `blob:`
+  /// or `data:` address, or one in a frame of another origin.
+  func testDownloadImageSavesThroughTheBrowsersDownloads() throws {
+    try server.write(page: "image.html", Self.imagePage)
+    try server.write(page: "synthetic-image.svg", Self.image)
+
+    let (app, window, _) = try launchWithPage("/image.html")
+    let image = web(in: window).images["A synthetic image"]
+
+    XCTAssertTrue(image.appears(timeout: 15), "the page shows no image")
+    XCTAssertTrue(server.waitForRequest("GET /synthetic-image.svg"), "the image never loaded")
+    // XCTest reports a page's image as not hittable, though it is on screen. A click at its
+    // center skips that check.
+    image.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
+
+    let download = app.menuItems["Download Image"]
+
+    XCTAssertTrue(
+      download.appears(timeout: 5),
+      "the menu has no Download Image: \(app.menus.menuItems.allElementsBoundByIndex.map(\.title))")
+    download.click()
+
+    let file = downloadsDirectory.appendingPathComponent("synthetic-image.svg")
+    let strays = FileManager.default.homeDirectoryForCurrentUser
+      .appendingPathComponent("Downloads/synthetic-image.svg")
+
+    XCTAssertTrue(
+      pollUntil(timeout: 20) { FileManager.default.fileExists(atPath: file.path) },
+      "no synthetic-image.svg in the test's downloads folder. The server saw "
+        + "\(server.requests("GET /synthetic-image.svg").count) requests for it, so a count of 1 "
+        + "means the download never reached the network. A copy in the developer's Downloads "
+        + "folder: \(FileManager.default.fileExists(atPath: strays.path)).")
+
+    XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), Self.image)
+    XCTAssertGreaterThan(
+      getxattr(file.path, "com.apple.quarantine", nil, 0, 0, 0), 0,
+      "the file has no quarantine mark")
+    XCTAssertTrue(
+      waitFor(statusMessage(in: window), timeout: 10) {
+        $0.contains("Downloaded synthetic-image.svg.")
+      },
+      "the status bar never named the download")
+  }
+
   /// Catches a download segment that names the wrong file, shows no percent or a percent that does
   /// not rise, does not count two downloads, cuts a long name in the wrong place, shows for a pane
   /// that is not focused, or stays after the downloads finish. The server sends each slow file a
```
