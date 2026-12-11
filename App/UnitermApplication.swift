import AppKit
import OSLog
import WindowKit

/// The app's `NSApplication`. It hands each event to pick mode's gate before anything else sees
/// it. Local event monitors run inside `sendEvent`, so filtering ahead of `super` keeps every
/// applet's own monitor from acting on a click that only picks.
@MainActor
class UnitermApplication: NSApplication {
  /// Whether a quit already waits for the layout read. The delegate answers it.
  ///
  /// A second `terminate(_:)` while a `terminateLater` is pending ends the process at once. It
  /// never reaches the delegate, and the launch does not finish. The guard here covers every quit
  /// that comes through `terminate(_:)`.
  ///
  /// The Quit menu item is proved to come that way, by a UI test. A quit Apple event is assumed to,
  /// as the Dock, another app, or a logout sends one. AppKit's routing of that event is not
  /// documented, and no test can send it.
  var holdsQuit: @MainActor () -> Bool = { false }

  /// Called for each quit the guard drops. A UI test's hook listens.
  var droppedQuit: @MainActor () -> Void = {}

  private let logger = Logger(subsystem: "dev.uniterm.app", category: "app")

  override func terminate(_ sender: Any?) {
    if holdsQuit() {
      logger.log("A repeat quit during the layout read was dropped")
      droppedQuit()
      return
    }

    super.terminate(sender)
  }

  override func sendEvent(_ event: NSEvent) {
    guard let event = PickEventGate.apply(event) else { return }

    super.sendEvent(event)
  }
}
