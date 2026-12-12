import AppKit
import Theme

/// Stands in for a part of the saved layout that this build cannot read: a node of an unknown
/// kind, a damaged node, or a group around one.
///
/// It runs nothing and reads nothing in the bytes it keeps. The window writes the bytes back in the
/// pane's slot, unchanged and never wrapped in a pane, so a build that reads them finds what it
/// wrote. Closing the pane puts them on the reopen list, as closing a placeholder does.
///
/// A program sees it as it sees a placeholder. Its description holds no kept bytes, so nothing a
/// program reads or sends reaches them.
@MainActor
public final class StandInApplet: Applet {
  public static let typeIdentifier = "stand-in"

  public let typeID = StandInApplet.typeIdentifier
  public let view: NSView
  public let title = "Unread part of the layout"
  public let segments: [AppletSegment] = []
  public let isRunningSomething = false
  public weak var host: (any AppletHost)?

  public let publishedTabs: AppletTabList

  /// The exact bytes the layout file held for the node.
  public let keptBytes: Data

  /// The kind the bytes name, when they name one as text. It is shown, never acted on.
  public let keptKind: String?

  private let panel: PlaceholderView

  public init(keeping bytes: Data, kind: String?) {
    keptBytes = bytes
    keptKind = kind
    publishedTabs = AppletTabList(first: AppletTab(id: .make(), title: "Unread part of the layout"))

    let panel = PlaceholderView(
      heading: "This part of the layout could not be read",
      reason: Self.reason(bytes: bytes.count),
      detail: kind.map { "Saved as a \u{201C}\($0)\u{201D} node" } ?? "")
    self.panel = panel
    view = panel
    panel.setAccessibilityIdentifier("stand-in-pane")

    panel.onClose = { [weak self] in
      guard let self else { return }

      host?.appletDidExit(self)
    }
  }

  public func start(origin: StartOrigin) {}
  public func close() {}

  public func focus() {
    view.window?.makeFirstResponder(view)
  }

  public func describe() -> AppletDescription {
    AppletDescription(type: StandInApplet.typeIdentifier, version: 0, payload: .null)
  }

  public func apply(_ palette: ThemePalette) {
    panel.apply(palette)
  }

  public func inspectionSections() -> [AppletInspectionSection] {
    [
      AppletInspectionSection(
        id: "stand-in", heading: "Stand-in",
        fields: [
          .text("reason", "Why it was not read", Self.reason(bytes: keptBytes.count)),
          .text("kept-kind", "Kept kind", keptKind ?? ""),
          .number("kept-bytes", "Kept bytes", keptBytes.count),
        ])
    ]
  }

  private static func reason(bytes: Int) -> String {
    let noun = bytes == 1 ? "byte" : "bytes"

    return
      "This version of uniterm cannot read it. Its \(bytes) saved \(noun) are kept as they were and saved again unchanged."
  }
}
