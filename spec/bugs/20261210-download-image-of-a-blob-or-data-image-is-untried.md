# Download Image on an image with a blob: or data: address is untried

**Status:** open
**Validation:** not confirmed; no run tried it, and the outcome is WebKit's.
**Found:** 2026-12-10, while fixing Download Image

## Observed

Download Image is the browser's own since 2026-12-10. It reads the address of the image under the click and passes it
to `WKWebView.startDownload(using:)`. `SchemePolicy.decideDownload` in
`Packages/UnitermKit/Sources/BrowserModel/SchemePolicy.swift:100-116` refuses only `javascript:`, `file:`, and an
empty scheme. So a `blob:` or `data:` address is allowed and goes to WebKit as a plain request.

What WebKit does with such a request is not known. It may save the image, save nothing, or fail with an error the
status bar shows. A `blob:` address belongs to the page's own process, so a download started outside it may not
resolve. The file name for either is not known either.

## Repro

Not run.

1. Open a page that shows `<img src="data:image/svg+xml,...">`, and one that sets an image's `src` to an address from
   `URL.createObjectURL`.
2. Right-click each image and choose **Download Image**.
3. Expected: a file lands in the browser's downloads folder with a sensible name, or the status bar says why not.

A UI test settles it. `BrowserPageUITests/testDownloadImageSavesThroughTheBrowsersDownloads` is the model.

## Fix

Depends on the run. If WebKit saves both, add the two cases to the UI test and close this. If one saves nothing, the
options are to read the image's bytes in the page and save them through the browser's downloads, or to refuse the
scheme with a message. That is a design call.
