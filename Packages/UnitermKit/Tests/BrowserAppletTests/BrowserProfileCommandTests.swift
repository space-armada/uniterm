import AppKit
import AppletKit
import XCTest

@testable import BrowserApplet

/// The profile command, run against a real browser view in a window.
@MainActor
final class BrowserProfileCommandTests: XCTestCase {
  /// Catches a Show Profile command that shows nothing, and one that toggles, so a second run
  /// closes the popover the command names as shown.
  func testShowProfileOpensTheProfilePopoverAndLeavesItOpen() async throws {
    let harness = try await BrowserHarness.make(hosting: .window)
    defer { harness.stop() }

    let window = try XCTUnwrap(harness.window)
    window.isReleasedWhenClosed = false
    window.orderFrontRegardless()
    defer { window.close() }

    window.contentView?.layoutSubtreeIfNeeded()

    let command = try XCTUnwrap(
      BrowserApplet.commandSet.commands.first { $0.name == "show-profile" }, "no Show Profile")
    let name = harness.applet.content.profilePopover.nameLabel

    XCTAssertTrue(command.isAvailable(harness.applet))
    XCTAssertNotEqual(name.window?.isVisible, true, "the popover shows before the command")

    command.run(harness.applet)

    XCTAssertEqual(name.window?.isVisible, true, "the command shows no popover")

    command.run(harness.applet)

    // A popover that closes stays on screen while it fades, so give a close the time to finish.
    try await Task.sleep(for: .milliseconds(600))

    XCTAssertEqual(name.window?.isVisible, true, "a second run closed the popover")
  }
}
