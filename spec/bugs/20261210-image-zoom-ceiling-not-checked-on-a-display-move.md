# An image zoomed to its ceiling passes it on a sharper display, and Zoom In then zooms out

**Status:** fixed 2026-12-10
**Fixed:** 2026-12-10. `ZoomViewport.clampScale(backing:)` brings a scale past the ceiling down to it, around the
pane's center. `ImageViewerView` calls it from `viewDidChangeBackingProperties`, `viewDidMoveToWindow` (only with a
window), and `restore`, before the layers are placed. `ViewportChange.resized` is removed. The image now shrinks to
the new ceiling on a move to a sharper display, and Zoom In at the ceiling changes nothing.
**Found:** 2026-12-10, while writing hand-check guides
**Estimate:** small; no open design decisions. Clamp on the move. The other option only rewrites the Decision Log to
match the code, so it drops the 32 device-pixel guarantee. A package test can fail first, per the Repro. The critic
widened the fix to `restore` and to a tab that returns to the window. See "Sweep critique".

## Observed

By trace, not by a run. An image is zoomed as far as it goes on a display of scale 1. The window then moves to a
display of scale 2. The image keeps its scale in points, so one image pixel now covers 64 device pixels. UTERM-006's
Decision Log sets the limit: "The most an image magnifies is 32 device pixels per image pixel"
(`spec/proposals/UTERM-006-image-viewer-applet.md:775-776`).

The next zoom action then goes the wrong way:

- Zoom In halves the magnification. It asks for twice the scale, and the clamp answers with the new ceiling, which is
  half the scale on screen.
- A pinch outward snaps the image down to the same ceiling.
- For a file at 72 dots per inch, the status bar reads 3,200%. A program that may see the image and asks for that same
  zoom is refused with "the most this image zooms is 16 times actual size". A program that may not see it is not
  refused (`ImageViewerApplet+Remote.swift:275`). Its request is held at the ceiling, so its zoom shrinks the image.

A move the other way, from scale 2 to scale 1, breaks nothing. The image sits at half the new ceiling.

## Cause

`ZoomViewport.maxScale(backing:)` in `Packages/UnitermKit/Sources/ImageViewerModel/ZoomViewport.swift:57-59` is the
ceiling: 32 divided by the display's scale, in points per image pixel. Only `setScale` reads it, at line 115, so the
ceiling applies when a zoom action runs and at no other time.

`ImageViewerView.viewDidChangeBackingProperties` in
`Packages/UnitermKit/Sources/ImageViewerApplet/ImageViewerView.swift:298-302` places the layers and calls
`onGeometryChange`. That leads to `ImageViewerApplet.geometryChanged` and `viewportChanged`, which pick a new tile
level and a sharper backdrop. Nothing on that path clamps the scale.

The trace for Zoom In: the scale is 32 and the display's scale is 2. `steppedScale(zoomingIn: true)` gives 64.
`setScale(64, backing: 2)` clamps to `maxScale`, which is 16. Zoom Out also lands on 16.

No tile or memory bound is passed. `TileLevel` caps the decode at the image's own size, so the cost is the wrong
magnification and the backwards step.

## Repro

Not run. No test moves a window between two real displays. `backingScaleSource` on the view stands in for the display,
and `ImageZoomTests/testAChangeOfDisplayScaleRequestsNewPixels` already uses it for a move.

1. Set the stand-in scale to 1, show an image, and zoom in until the scale stops growing.
2. Set the stand-in scale to 2 and call `viewDidChangeBackingProperties()`.
3. Expected: the scale is at most `maxScale(backing: 2)`. Actual, by the trace: the scale is unchanged, at twice that.
4. Call Zoom In. Expected: nothing changes, as at any ceiling. Actual, by the trace: the scale halves.

## Fix

One design call: what a display move does to an image past the new ceiling.

- Clamp on the move. `viewDidChangeBackingProperties` brings the scale down to the new ceiling, around the pane's
  center. The limit in the Decision Log then holds at all times, and every zoom action keeps its direction. The image
  gets smaller on screen as the window lands on the sharper display.
- Keep the scale across the move, and make a zoom-in at or past the ceiling do nothing. The image keeps its size on
  screen. The limit then binds zoom actions only, so the Decision Log line needs new wording, and a program's `zoom`
  can still be refused for the scale the pane already shows.

The limit is a work-queue best guess of 2026-11-07, not a value the user set.

`ViewportChange.resized` in `ImageViewerView.swift:71-72` is documented for this event and is never sent. The owner
ignores the case it is handed (`ImageViewerApplet.swift:333`), and `onGeometryChange` carries the event. The fix
either sends the case or removes it.

## Sweep critique, 2026-12-10

A critic checked the estimate and found no decision that is not trivial. It added these points.

- Clamping is also the plain behavior. Keeping the scale would need a rule in every zoom path for a scale already past
  the ceiling: Zoom In and Out, pinch, actual size, a program's `scale`, and `restore`.
- `restore` in `ImageViewerView.swift` can put a viewport from before the move back past the ceiling. `zoomRefused`
  calls it with `lastGood`, which still holds the old viewport until a tile at the new zoom arrives. The fix clamps
  there too.
- A tab hidden during the move is out of the view hierarchy. Whether AppKit calls `viewDidChangeBackingProperties` when
  it returns is not confirmed. The fix also clamps in `viewDidMoveToWindow`.
- The clamp runs only when the scale is past the ceiling, so a harmless move does not recompute the center.
- Remove `ViewportChange.resized`. Sending it would run `viewportChanged` twice for one event.
- A program's `zoom` still waiting when the window moves settles at the clamped scale. That matches "holds at the
  ceiling" in UTERM-006.
