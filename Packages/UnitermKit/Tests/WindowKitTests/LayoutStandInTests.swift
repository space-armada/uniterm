import AppKit
import AppletKit
import LayoutKit
import PaneModel
import XCTest

@testable import WindowKit

/// A launch keeps every window and pane it can read when the layout file holds a node or a window
/// it cannot. The part it cannot read opens as a stand-in and is saved back byte for byte.
@MainActor
final class LayoutStandInTests: XCTestCase {
  private var directory: URL!

  override func setUp() async throws {
    directory = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("uniterm-standin-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDown() async throws {
    try? FileManager.default.removeItem(at: directory)
  }

  private var layoutFile: URL { directory.appendingPathComponent("layout.json") }

  private let frame = #""frame":{"x":100,"y":100,"width":900,"height":600}"#

  private func pane(_ id: Int, _ title: String) -> String {
    #"{"kind":"pane","id":\#(id),"applet":{"type":"fake","version":1,"payload":"\#(title)"}}"#
  }

  private func plant(_ windows: [String], extra: String = "") throws {
    let text = #"{"version":6,"windows":[\#(windows.joined(separator: ","))]\#(extra)}"#
    try Data(text.utf8).write(to: layoutFile)
  }

  private func launch() async throws -> LaunchFixture {
    let fixture = LaunchFixture(directory: directory)
    addTeardownBlock { @MainActor in fixture.cleanUp() }

    _ = try await fixture.launched()
    return fixture
  }

  private func written(after fixture: LaunchFixture) throws -> String {
    fixture.persistence.saveForQuit()
    return String(decoding: try Data(contentsOf: layoutFile), as: UTF8.self)
  }

  /// The future node of each test. The number is one a double would round, so a rewrite through
  /// a parsed value would change it.
  private let future = #"{"kind":"tabs", "id":4,"n":12345678901234567890}"#

  private func standIns(in controller: MainWindowController) -> [NodeID] {
    controller.paneIDs.filter { controller.paneArea.applet(for: $0) is StandInApplet }
  }

  // MARK: Stand-in pane

  /// Catches a node of an unknown kind that costs the window, takes the ID in its bytes, or is
  /// saved as a pane that wraps it. The sibling pane and the second window restore, the stand-in
  /// takes an ID above the mark, and its bytes come back in its slot.
  func testAnUnknownNodeOpensAsAStandInPaneAndIsWrittenBackInItsSlot() async throws {
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":0.5,"node":\#(pane(1, "a"))},{"weight":0.5,"node":\#(future)}]}"#
    try plant([
      #"{\#(frame),"highWaterMark":5,"tree":\#(tree)}"#,
      #"{\#(frame),"highWaterMark":1,"tree":\#(pane(1, "b"))}"#,
    ])

    let fixture = try await launch()
    let first = fixture.windows.controllers[0]

    XCTAssertEqual(fixture.windows.controllers.count, 2)
    XCTAssertEqual(first.paneArea.applets.map(\.typeID), ["fake", StandInApplet.typeIdentifier])
    XCTAssertEqual(fixture.windows.controllers[1].paneArea.applets.map(\.title), ["b"])

    let standIn = try XCTUnwrap(standIns(in: first).first)
    XCTAssertGreaterThan(standIn.rawValue, 5)
    XCTAssertFalse(first.paneIDs.contains(NodeID(rawValue: 4)), "the ID in the bytes resolved")

    let text = try written(after: fixture)
    XCTAssertTrue(text.contains(#"{"weight":0.5,"node":\#(future)}"#), text)
    XCTAssertFalse(text.contains(#""kind":"stand-in""#), text)
  }

  /// Catches a stand-in that loses its bytes, or comes back wrapped as a pane, after a close and a
  /// reopen. Closing puts its bytes on the reopen list, and the reopened pane writes them back.
  func testAStandInClosedAndReopenedStillWritesItsBytesInItsSlot() async throws {
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":0.5,"node":\#(pane(1, "a"))},{"weight":0.5,"node":\#(future)}]}"#
    try plant([#"{\#(frame),"highWaterMark":5,"tree":\#(tree)}"#])

    let fixture = try await launch()
    let controller = fixture.first
    let standIn = try XCTUnwrap(standIns(in: controller).first)

    controller.paneArea.focus(standIn)
    controller.dispatch(.close)

    XCTAssertTrue(standIns(in: controller).isEmpty)

    await controller.reopenClosed()

    let reopened = try XCTUnwrap(standIns(in: controller).first)
    XCTAssertNotEqual(reopened, standIn, "a reopen takes a fresh ID")

    let text = try written(after: fixture)
    XCTAssertTrue(text.contains(#""node":\#(future)}"#), text)
    XCTAssertFalse(text.contains(#""kind":"stand-in""#), text)
  }

  /// Catches a stand-in that takes the ID in its own bytes when the window's mark is missing or of
  /// the wrong type. The mark then comes from the IDs the reader met, kept nodes included, so the
  /// stand-in's fresh ID is above 4.
  func testAStandInNeverTakesAnIDTheReaderMetInItsBytes() async throws {
    let kept = #"{"kind":"future","id":4}"#
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":1,"node":\#(pane(1, "a"))},{"weight":1,"node":\#(kept)}]}"#
    try plant([#"{\#(frame),"highWaterMark":[1],"tree":\#(tree)}"#])

    let fixture = try await launch()
    let standIn = try XCTUnwrap(standIns(in: fixture.first).first)

    XCTAssertGreaterThan(standIn.rawValue, 4, "the stand-in took an ID the file names inside it")
  }

  /// Catches a stand-in whose description hands its kept bytes to a program. A program reads the
  /// pane as it reads a placeholder: a type and nothing it holds.
  func testAProgramSeesAStandInWithoutItsBytes() async throws {
    try plant([#"{\#(frame),"highWaterMark":5,"tree":\#(future)}"#])

    let fixture = try await launch()
    let controller = fixture.first
    let applet = try XCTUnwrap(controller.paneArea.applet(for: controller.paneIDs[0]))

    XCTAssertEqual(applet.typeID, StandInApplet.typeIdentifier)
    XCTAssertNil(applet.describe().verbatim)
    XCTAssertEqual(applet.describe().payload, .null)
    XCTAssertFalse(applet.isRunningSomething)
  }

  /// Catches a focus inside kept bytes that is dropped, and a save with no change that writes the
  /// stand-in's fresh ID as the focus. The focus goes to the stand-in, and the save writes the
  /// file's focus back.
  func testAFocusInsideKeptBytesFocusesTheStandInAndASaveKeepsIt() async throws {
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":0.5,"node":\#(pane(1, "a"))},{"weight":0.5,"node":\#(future)}]}"#
    try plant([#"{\#(frame),"focusedPane":4,"highWaterMark":5,"tree":\#(tree)}"#])

    let fixture = try await launch()
    let controller = fixture.first

    XCTAssertEqual(controller.focusedPane, standIns(in: controller).first)

    let text = try written(after: fixture)
    XCTAssertTrue(text.contains(#""focusedPane":4,"#), text)
  }

  /// Catches a focus under a node the reader stopped on before it met the focused ID, that lands
  /// on the stand-in or is saved as the file named it. The split's bad axis stops the reader before
  /// its children. The window focuses its first pane, and a save writes that pane's ID.
  func testAFocusTheReaderNeverMetFocusesTheFirstPaneAndASaveWritesIt() async throws {
    let unread =
      #"{"kind":"split","id":4,"axis":"diagonal","children":[{"weight":1,"node":\#(pane(2, "x"))},{"weight":1,"node":\#(pane(3, "y"))}]}"#
    let tree =
      #"{"kind":"split","id":6,"axis":"row","children":[{"weight":0.5,"node":\#(pane(5, "a"))},{"weight":0.5,"node":\#(unread)}]}"#
    try plant([#"{\#(frame),"focusedPane":3,"highWaterMark":6,"tree":\#(tree)}"#])

    let fixture = try await launch()
    let controller = fixture.first

    XCTAssertEqual(controller.paneIDs.first, NodeID(rawValue: 5))
    XCTAssertEqual(controller.focusedPane, NodeID(rawValue: 5))

    let text = try written(after: fixture)
    XCTAssertTrue(text.contains(#""focusedPane":5,"#), text)
    XCTAssertTrue(text.contains(#""node":\#(unread)}"#), text)
  }

  // MARK: Stand-in window

  /// Catches a window with no tree, or with a member this build does not know, that costs the file
  /// or is saved without its bytes. It opens as a stand-in window apart from the main windows, so
  /// no program lists it and no pane moves into it. Its bytes come back in its place.
  func testAnUnreadableWindowOpensAsAStandInWindowAndIsWrittenBackInPlace() async throws {
    let noTree = #"{\#(frame),"highWaterMark":3}"#
    let unknown = #"{\#(frame),"tabs":[1],"tree":\#(pane(1, "x"))}"#
    try plant([noTree, #"{\#(frame),"tree":\#(pane(1, "b"))}"#, unknown])

    let fixture = try await launch()

    XCTAssertEqual(fixture.windows.controllers.count, 1)
    XCTAssertEqual(
      fixture.windows.keptWindows.map(\.kept.bytes), [noTree, unknown].map { Data($0.utf8) })

    for kept in fixture.windows.keptWindows {
      XCTAssertEqual(kept.window?.styleMask, [.titled, .closable])
    }

    let text = try written(after: fixture)
    XCTAssertTrue(text.hasPrefix(#"{"version":6,"windows":[\#(noTree),{"#), text)
    XCTAssertTrue(text.hasSuffix(#",\#(unknown)]}"#), text)
  }

  /// Catches a launch whose every window is a stand-in that leaves the user with no usable window.
  /// A default window opens beside the stand-in.
  func testALaunchWhoseEveryWindowIsAStandInAlsoOpensADefaultWindow() async throws {
    try plant([#"{\#(frame),"highWaterMark":3}"#])

    let fixture = try await launch()

    XCTAssertEqual(fixture.windows.keptWindows.count, 1)
    XCTAssertEqual(fixture.windows.controllers.count, 1)
    XCTAssertEqual(fixture.first.paneArea.applets.map(\.title), ["new"])
  }

  /// Catches a closed stand-in window that a save still writes. Closing it discards the kept
  /// window, as closing any window discards its panes.
  func testClosingAStandInWindowDiscardsIt() async throws {
    let kept = #"{\#(frame),"highWaterMark":3}"#
    try plant([kept, #"{\#(frame),"tree":\#(pane(1, "b"))}"#])

    let fixture = try await launch()
    fixture.windows.keptWindows[0].window?.close()

    XCTAssertTrue(fixture.windows.keptWindows.isEmpty)

    let text = try written(after: fixture)
    XCTAssertFalse(text.contains(kept), text)
  }

  // MARK: Top level

  /// Catches a top-level member this build does not know that a launch and a save drop.
  func testAnUnknownTopLevelMemberSurvivesALaunchAndASave() async throws {
    try plant([#"{\#(frame),"tree":\#(pane(1, "b"))}"#], extra: #","later": {"x" : 1.50}"#)

    let fixture = try await launch()

    let text = try written(after: fixture)
    XCTAssertTrue(text.hasSuffix(#","later":{"x" : 1.50}}"#), text)
  }
}
