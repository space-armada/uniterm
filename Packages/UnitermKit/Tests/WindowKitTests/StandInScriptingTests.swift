import AppKit
import AppletKit
import LayoutKit
import PaneModel
import ScriptHost
import ScriptWire
import XCTest

@testable import WindowKit

/// A program meets a stand-in pane as it meets a placeholder pane, and never meets a stand-in
/// window at all. These drive the program-facing calls, not the window's own state.
@MainActor
final class StandInScriptingTests: XCTestCase {
  private let future = Data(#"{"kind":"tabs","id":4,"n":12345678901234567890}"#.utf8)

  private func makeFixture() -> ScriptingFixture {
    let fixture = ScriptingFixture()
    addTeardownBlock { @MainActor in
      for kept in fixture.windows.keptWindows { kept.window?.close() }
      fixture.cleanUp()
    }
    return fixture
  }

  /// A restored window that holds a fake pane 1, a placeholder pane 2, and a stand-in. The caller
  /// is pane 1, remote-controlled.
  private func standInWindow(_ fixture: ScriptingFixture) throws -> (
    controller: MainWindowController, standIn: NodeID, placeholder: NodeID
  ) {
    _ = try fixture.openWindow()

    fixture.restoredBox.refused = ["future"]

    let tree = SavedNode.split(
      id: NodeID(rawValue: 3), axis: .row,
      children: [
        SavedChild(
          node: .pane(
            id: NodeID(rawValue: 1),
            applet: AppletDescription(type: "fake", version: 1, payload: .null)), weight: 1),
        SavedChild(
          node: .pane(
            id: NodeID(rawValue: 2),
            applet: AppletDescription(
              type: "future", version: 9, payload: .null,
              verbatim: Data(#"{"type":"future","version":9,"payload":null}"#.utf8))),
          weight: 1),
        SavedChild(node: .kept(KeptNode(bytes: future, kind: "tabs")), weight: 1),
      ])
    let saved = SavedWindow(
      frame: CGRect(x: 0, y: 0, width: 1200, height: 700), screen: nil, tree: tree,
      focusedPane: NodeID(rawValue: 1), highWaterMark: 4)

    let controller = fixture.windows.open(restoring: RestoredWindow(saved: saved))
    controller.window?.contentView?.layoutSubtreeIfNeeded()

    let caller = NodeID(rawValue: 1)
    controller.enableRemoteControl(caller)
    fixture.caller = ScriptCaller(connection: 1, window: controller.scriptWindowID, pane: caller)

    let standIn = try XCTUnwrap(
      controller.paneIDs.first { controller.paneArea.applet(for: $0) is StandInApplet })
    let placeholder = NodeID(rawValue: 2)

    XCTAssertTrue(controller.paneArea.applet(for: placeholder) is PlaceholderApplet)

    return (controller, standIn, placeholder)
  }

  /// What a call ends in: the failure's kind, or nil when it succeeded.
  private func outcome(_ body: () async throws -> ScriptValue) async -> String {
    do {
      _ = try await body()
      return "succeeded"
    } catch let error as ScriptCallError {
      return "\(error.kind)"
    } catch {
      return "threw \(type(of: error))"
    }
  }

  /// Catches a program command that reaches a stand-in's kept bytes, or that treats a stand-in
  /// otherwise than a placeholder restored from the same file. The user's grant of control, a
  /// pane command, and a split beside each pane end the same way for both, and neither shows in a
  /// program's listing. The file still holds the kept bytes as they were.
  func testAProgramCommandActsOnAStandInAsOnAPlaceholder() async throws {
    let fixture = makeFixture()
    let (controller, standIn, placeholder) = try standInWindow(fixture)

    controller.enableRemoteControl(standIn)
    controller.enableRemoteControl(placeholder)

    XCTAssertEqual(
      controller.control(of: standIn).access, controller.control(of: placeholder).access)

    func target(_ pane: NodeID) -> ScriptTarget {
      fixture.target(ScriptPaneReference(window: controller.scriptWindowID, pane: pane.rawValue))
    }

    var outcomes: [NodeID: [String]] = [:]

    for pane in [standIn, placeholder] {
      let command = await outcome {
        try await fixture.scripting.sendCommand(
          to: target(pane), appletType: "fake", schemaVersion: ScriptSchemaVersion(major: 0),
          command: "read", arguments: "{}", caller: fixture.caller, budget: .testing,
          stillAllowed: {})
      }

      let split = await outcome {
        try await fixture.openPane(kind: "terminal", target: target(pane), axis: .row)
      }

      outcomes[pane] = [command, split]
    }

    XCTAssertEqual(outcomes[standIn], outcomes[placeholder])
    XCTAssertNotEqual(outcomes[standIn]?.first, "succeeded")

    let listed = "\(try fixture.listPanes(window: controller.scriptWindowID))"
    XCTAssertFalse(listed.contains(StandInApplet.typeIdentifier), listed)
    XCTAssertFalse(listed.contains("placeholder"), listed)
    XCTAssertFalse(listed.contains("12345678901234567890"), "a listing read the kept bytes")

    let written = try LayoutCodec.encode(fixture.windows.savedLayout())
    XCTAssertNotNil(written.range(of: future), "the kept bytes changed after the program's calls")
  }

  /// Catches a stand-in window that a program can list, address, or move a pane into. With one
  /// open, the program's window listing is the same as without it, no identity it hands out names
  /// it, and a pane popped out of a window lands in a new main window, never in the stand-in.
  func testAStandInWindowIsNeitherListedNorATarget() async throws {
    let fixture = makeFixture()
    let (controller, _) = try fixture.openWindow()
    let before = try fixture.listWindows()

    let kept = fixture.windows.open(keeping: KeptNode(bytes: Data(#"{"frame":1}"#.utf8)))

    XCTAssertEqual(try fixture.listWindows(), before)
    XCTAssertEqual(fixture.windows.controllers.map(\.scriptWindowID), [controller.scriptWindowID])

    let second = try XCTUnwrap(controller.openPane(.terminalShell, axis: .row))
    try fixture.windows.popOutPane(second, from: controller)

    let popped = try XCTUnwrap(fixture.windows.controllers.last)
    XCTAssertTrue(popped.paneIDs.contains(second), "the pane did not land in a main window")
    XCTAssertEqual(fixture.windows.keptWindows.map { $0 === kept }, [true])
    XCTAssertEqual(fixture.windows.controllers.count, 2)

    for window in fixture.windows.controllers {
      XCTAssertNotNil(fixture.windows.controller(forScriptWindow: window.scriptWindowID))
    }
  }
}
