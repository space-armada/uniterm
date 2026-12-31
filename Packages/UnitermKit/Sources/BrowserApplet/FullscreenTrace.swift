import AppKit
import os

/// Logs where a fullscreen page's view goes, so a page that never comes back to its pane leaves a
/// record of who held it and when. The UI tests' kept log collects this category, beside WebKit's
/// own `Fullscreen` lines.
///
/// A line names windows and views by their type. It never names the page.
@MainActor
enum FullscreenTrace {
  private static let logger = Logger(subsystem: "dev.uniterm.app", category: "fullscreen")

  static func log(_ message: String) {
    logger.log("\(message, privacy: .public)")
  }

  /// The type of the window and of the view that hold `view`.
  static func place(of view: NSView) -> String {
    let window = view.window.map { "\(type(of: $0)), visible \($0.isVisible)" } ?? "none"
    let parent = view.superview.map { "\(type(of: $0))" } ?? "none"

    return "window \(window), superview \(parent)"
  }
}
