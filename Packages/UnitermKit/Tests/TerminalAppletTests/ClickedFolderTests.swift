import AppKit
import AppletKit
import AppletTestSupport
import DirectoryTestSupport
import LookupWire
import SourceAccess
import XCTest

@testable import TerminalApplet

/// A shell for a clicked folder runs only in the folder the click checked. The engine is a fake, and
/// `TerminalSessionIntegrationTests` proves what the real one does with what it is told.
@MainActor
final class ClickedFolderTests: XCTestCase {
  private let engine = FakeEngine()
  private let checked = LookupFolderID(device: 3, inode: 41)
  private var hosts: [RecordingHost] = []

  private func clicked() async -> TerminalApplet {
    let folder = URL(fileURLWithPath: "/synthetic/clicked")
    let host = RecordingHost()
    hosts.append(host)

    let applet = TerminalApplet(
      engine: engine,
      opening: SourceFile(folder, without: CocoaError(.fileReadUnknown), clickedFolder: checked),
      startDirectory: folder.path, directories: .testing(home: "/synthetic/home"))
    applet.host = host
    applet.start(origin: .user)
    addTeardownBlock { @MainActor in applet.close() }
    await applet.settleStarts()

    return applet
  }

  /// Catches a shell for a clicked folder started with the path alone, in whatever is there by then.
  func testTheShellIsHeldToTheClickedFolder() async throws {
    _ = await clicked()

    XCTAssertEqual(engine.sessions.map(\.launch.requiredFolder), [checked])
  }

  /// Catches a refusal that says nothing, that takes the pane with it, or that a focus tries again
  /// by itself.
  func testARefusedFolderSaysWhyAndStartsNothingElseByItself() async throws {
    let applet = await clicked()
    let session = try XCTUnwrap(engine.sessions.first)

    session.onEvent?(.startFolderRefused)
    session.onEvent?(.exited)
    applet.focus()
    await applet.settleStarts()

    XCTAssertTrue(session.closed)
    XCTAssertEqual(engine.sessions.count, 1)
    XCTAssertTrue(applet.isWaitingForDirectory)
    XCTAssertEqual(
      applet.selectedTab?.unchecked?.reason,
      "It is not the folder that was clicked, so nothing was started there.")
    XCTAssertFalse(hosts[0].exited)
  }

  /// Catches a Try Again that forgets the clicked folder, and a Start in Home that keeps it and so
  /// can never start.
  func testTryAgainKeepsTheClickedFolderAndStartInHomeDropsIt() async throws {
    let applet = await clicked()

    engine.sessions[0].onEvent?(.startFolderRefused)
    applet.tryAgain()
    await applet.settleStarts()

    XCTAssertEqual(engine.sessions.map(\.launch.requiredFolder), [checked, checked])

    guard engine.sessions.count == 2 else { return }

    engine.sessions[1].onEvent?(.startFolderRefused)
    applet.startSelectedTabInHome()

    XCTAssertEqual(engine.sessions.map(\.launch.requiredFolder), [checked, checked, nil])
    XCTAssertEqual(engine.sessions.last?.launch.workingDirectory.path, "/synthetic/home")
  }
}
