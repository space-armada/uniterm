import XCTest

extension UnitermUITestCase {
  /// The one way a UI test puts a window in full screen, by its green button. It waits for the
  /// window to fill the screen's width.
  ///
  /// A test whose pointer stays where that button was leaves it over the next launch's window, and
  /// the next tests lose their keys partway through. So a teardown block, which also runs when the
  /// test fails partway, moves the pointer to the window's middle before the app is ended. Staying
  /// in full screen does no such harm, so the block leaves the window as it is.
  func enterFullScreen(_ window: XCUIElement) {
    addTeardownBlock { @MainActor in
      if window.exists {
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).hover()
      }
    }

    window.buttons[XCUIIdentifierFullScreenWindow].click()

    XCTAssertTrue(
      pollUntil(timeout: 20) { window.frame.size.width >= (NSScreen.main?.frame.width ?? 1) - 2 },
      "the window never went full screen")
  }
}
