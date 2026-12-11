import AppKit
import XCTest

/// A throwaway repro, never merged. It reaches two apps that the CI job keeps running across two
/// UI runs, so each app gets an automation session from each run's testmanagerd.
///
/// The test never launches or quits either app. A launch would make a new process, which holds no
/// earlier session.
final class AutomationSessionReproUITests: XCTestCase {
  @MainActor
  func testReachTheLongLivedApps() throws {
    for bundle in ["com.apple.TextEdit", "com.apple.finder"] {
      let app = XCUIApplication(bundleIdentifier: bundle)

      XCTAssertNotEqual(app.state, .notRunning, "\(bundle) must already run")

      app.activate()

      XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "\(bundle) never came forward")

      let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
        .processIdentifier

      print(
        "repro: reached \(bundle) pid=\(pid.map(String.init) ?? "none") windows=\(app.windows.count)"
      )
    }
  }
}
