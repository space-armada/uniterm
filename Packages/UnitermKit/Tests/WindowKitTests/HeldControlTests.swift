import AppKit
import AppletFixtures
import AppletKit
import LayoutKit
import PaneModel
import XCTest

@testable import WindowKit

/// A pane's saved control and a group's saved controller record are each held as the bytes the
/// layout file had. A save writes them back until the user or a program changes that control or
/// record, and they travel with the pane on a move and through a close and a reopen.
///
/// Every fixture spells its control or record with odd spacing and key order, so a save that
/// re-encodes what it read cannot pass. These prove the window's rules over fixtures. They cannot
/// prove the badge on screen. `PlaceholderPaneReviewUITests` captures that.
@MainActor
final class HeldControlTests: XCTestCase {
  private func makeFixture() throws -> ExecPaneFixture {
    let fixture = try ExecPaneFixture()
    addTeardownBlock { @MainActor in fixture.cleanUp() }
    return fixture
  }

  private static let applet = #"{"type":"\#(PathsFixture.typeID)","version":1,"payload":null}"#

  /// A description no restorer reads, so its pane is a placeholder.
  private static let futureApplet = #"{"type":"synthetic-future-applet","version":1,"payload":7}"#

  private func pane(_ id: Int, control: String?, applet: String = HeldControlTests.applet)
    -> String
  {
    let member = control.map { #""control":\#($0),"# } ?? ""

    return #"{"kind":"pane","id":\#(id),\#(member)"applet":\#(applet)}"#
  }

  private func split(_ id: Int, _ first: String, _ second: String) -> String {
    #"{"kind":"split","id":\#(id),"axis":"row","children":[{"weight":0.5,"node":\#(first)},{"weight":0.5,"node":\#(second)}]}"#
  }

  /// Opens a window from layout text, the way a launch reads the file.
  private func restore(_ fixture: ExecPaneFixture, _ tree: String) throws -> MainWindowController {
    let text =
      #"{"version":6,"windows":[{"frame":{"x":0,"y":0,"width":900,"height":600},"highWaterMark":9,"tree":\#(tree)}]}"#
    let saved = try LayoutCodec.decode(Data(text.utf8)).windows[0]
    let controller = fixture.windows.open(restoring: RestoredWindow(saved: saved))

    fixture.prepare(controller)
    return controller
  }

  private func written(_ controller: MainWindowController) throws -> String {
    String(
      decoding: try LayoutCodec.encode(
        SavedLayout(windows: [try XCTUnwrap(controller.savedWindow())])),
      as: UTF8.self)
  }

  private func mark(_ controller: MainWindowController, _ pane: NodeID) -> PaneControlMark? {
    controller.paneArea.paneView(for: pane)?.controlMark
  }

  private static let unreadLine =
    "Holds control this version of uniterm cannot read. It is kept as it was."

  private func assertInert(
    _ controller: MainWindowController, _ pane: NodeID, _ label: String,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertNil(controller.execAttachments[pane], label, file: file, line: line)
    XCTAssertEqual(
      controller.control(of: pane).access, .disconnected, label, file: file, line: line)
    XCTAssertEqual(mark(controller, pane)?.isShown, true, label, file: file, line: line)
    XCTAssertNil(mark(controller, pane)?.savedIntent, label, file: file, line: line)
    XCTAssertTrue(
      mark(controller, pane)?.summary.contains(Self.unreadLine) == true,
      "\(label): \(mark(controller, pane)?.summary ?? [])", file: file, line: line)
  }

  /// A readable control with an exec driver, its members out of the writer's order.
  private let readable =
    #"{ "exec" : {"environmentKeys":[ ], "argv":["/bin/echo","held"]}, "driver":"exec", "access" : "remote-controlled" }"#

  /// One control this build cannot read for each way a control can be unread.
  private let unreadable = [
    "unknown access": #"{"access" : "synthetic-future-mode"}"#,
    "unknown driver": #"{"access":"remote-controlled", "driver":"synthetic-future-driver"}"#,
    "unknown member": #"{"access":"remote-controlled","driver":"none", "later":[1, 2]}"#,
    "unknown exec member":
      #"{"access":"disconnected","driver":"exec","exec":{"argv":["/bin/echo"], "limit":5}}"#,
  ]

  // MARK: Writing back

  /// Catches a readable control that a save rewrites in this build's own spelling, and one a run
  /// of its driver drops. The save writes the bytes the file had, the restored declaration is
  /// declared, and the saved mode shows.
  func testAReadableControlIsWrittenBackByteForByteWhileNothingChangesIt() async throws {
    let fixture = try makeFixture()
    let controller = try restore(fixture, pane(1, control: readable))
    let id = NodeID(rawValue: 1)

    XCTAssertEqual(
      controller.execAttachments[id]?.declaration.arguments, ["/bin/echo", "held"])
    XCTAssertEqual(mark(controller, id)?.savedIntent, .remoteControlled)
    XCTAssertTrue(try written(controller).contains(#""control":\#(readable),"#))

    controller.pushControl(controller.paneControls.set(driver: .exec, for: id), to: id)
    controller.pushControl(controller.paneControls.set(driver: .none, for: id), to: id)

    XCTAssertTrue(try written(controller).contains(#""control":\#(readable),"#))
  }

  /// Catches held bytes that outlive a change by the user. Enabling and then disconnecting the pane
  /// writes this build's own spelling of the control it has now.
  func testAUserChangeDropsTheHeldBytes() async throws {
    let fixture = try makeFixture()
    let controller = try restore(fixture, pane(1, control: readable))
    let id = NodeID(rawValue: 1)

    controller.enableRemoteControl(id)

    let enabled = try written(controller)
    XCTAssertFalse(enabled.contains(readable), enabled)
    XCTAssertTrue(
      enabled.contains(
        #""control":{"access":"remote-controlled","driver":"exec","exec":{"argv":["/bin/echo","held"],"environmentKeys":[]}}"#
      ), enabled)

    controller.disconnect(id)

    let disconnected = try written(controller)
    XCTAssertFalse(disconnected.contains(readable), disconnected)
    XCTAssertTrue(disconnected.contains(#""control":{"access":"disconnected","driver":"exec""#))
  }

  /// Catches held bytes that outlive a change by a program. A program that claims the only pane of
  /// a window sets its mode, and the save writes that mode.
  func testAProgramChangeDropsTheHeldBytes() async throws {
    let fixture = try makeFixture()
    let control = #"{"access" : "remote-controlled"}"#
    let controller = try restore(fixture, pane(1, control: control))

    XCTAssertNotNil(
      controller.claimOnlyPane(
        typeID: PathsFixture.typeID, for: GroupOwner(connection: 4), access: .remoteControlled))

    let text = try written(controller)
    XCTAssertFalse(text.contains(control), text)
    XCTAssertTrue(text.contains(#""control":{"access":"remote-controlled","driver":"none"}"#), text)
  }

  // MARK: A control this build cannot read

  /// Catches an unread control that declares a driver, shows a mode, or is lost on save. Each pane
  /// runs disconnected with no driver, its badge says what it holds, and the save writes its bytes.
  func testAControlThisBuildCannotReadIsInertShownAndWrittenBack() async throws {
    for (label, control) in unreadable {
      let fixture = try makeFixture()
      let controller = try restore(fixture, pane(1, control: control))

      assertInert(controller, NodeID(rawValue: 1), label)
      XCTAssertTrue(try written(controller).contains(#""control":\#(control),"#), label)
    }
  }

  /// Catches a readable declaration lost on a pane whose applet restores as a placeholder. A
  /// placeholder takes no declaration, so only the held bytes keep it.
  func testAReadableDeclarationOnAPlaceholderSurvivesASave() async throws {
    let fixture = try makeFixture()
    let controller = try restore(
      fixture, pane(1, control: readable, applet: Self.futureApplet))

    XCTAssertTrue(controller.paneArea.applet(for: NodeID(rawValue: 1)) is PlaceholderApplet)

    let text = try written(controller)
    XCTAssertTrue(text.contains(#""control":\#(readable),"applet":\#(Self.futureApplet)"#), text)
  }

  // MARK: A group's record

  private func group(record: String, inner: String) -> String {
    #"{"kind":"group","id":5,"source":1,"members":[2],"controller":\#(record),"node":\#(inner)}"#
  }

  /// Catches a record the selector accepts that a save rewrites, and records the selector refuses
  /// or that hold a member this build does not know, which a save drops. Each is written back as
  /// the file had it.
  func testAGroupRecordIsWrittenBackAsTheFileHadIt() async throws {
    let digest = String(repeating: "b", count: 64)

    for record in [
      #"{ "value":"\#(digest)", "kind":"version", "artifact":"file" }"#,
      #"{"artifact":"file","kind":"version","value":"too-short"}"#,
      #"{"artifact":"file","kind":"version","value":"\#(digest)", "later":true}"#,
      #"[ "not", "a", "record" ]"#,
    ] {
      let fixture = try makeFixture()
      let inner = split(3, pane(1, control: nil), pane(2, control: nil))
      let controller = try restore(fixture, group(record: record, inner: inner))

      let text = try written(controller)
      XCTAssertTrue(text.contains(#""controller":\#(record),"node""#), text)
    }
  }

  /// Catches a record the selector refuses that counts as read, so the inspector shows its strings
  /// as if it named a controller. It is held unread with its bytes, the inspector says so, and a
  /// save writes it back as the file had it.
  func testARecordTheSelectorRefusesIsHeldUnread() async throws {
    let fixture = try makeFixture()
    let record = #"{"artifact":"file", "kind":"version","value":"too-short"}"#
    let inner = split(3, pane(1, control: nil), pane(2, control: nil))
    let controller = try restore(fixture, group(record: record, inner: inner))

    let snapshot = try XCTUnwrap(controller.snapshot(of: NodeID(rawValue: 2), reading: .all))

    XCTAssertEqual(snapshot.groupRecord?.isReadable, false)
    XCTAssertEqual(snapshot.groupRecord?.verbatim, Data(record.utf8))

    let fields = PaneInspection.build(from: snapshot).sections.flatMap(\.fields)
    let shown = try XCTUnwrap(fields.first { $0.id == "group-record" })

    XCTAssertEqual(shown.value, .text("kept as written, this version of uniterm cannot read it"))
    XCTAssertTrue(try written(controller).contains(#""controller":\#(record),"node""#))
  }

  /// Catches held record bytes that outlive the user giving the group to another controller. The
  /// new owner acts from no pane of the group, so the group records nothing.
  func testGivingTheGroupAwayDropsTheHeldRecord() async throws {
    let fixture = try makeFixture()
    let digest = String(repeating: "b", count: 64)
    let record = #"{ "value":"\#(digest)", "kind":"version", "artifact":"file" }"#
    let inner = split(3, pane(1, control: nil), pane(2, control: nil))
    let controller = try restore(fixture, group(record: record, inner: inner))
    let authority = FakeControllerAuthority()

    fixture.windows.controllerAuthority = authority
    authority.acting[controller.scriptWindowID] = [8]

    controller.adoptGroup(of: NodeID(rawValue: 2), by: GroupOwner(connection: 8))

    XCTAssertEqual(controller.paneArea.tree.groups.first?.owner, GroupOwner(connection: 8))

    let text = try written(controller)
    XCTAssertFalse(text.contains("controller"), text)
  }

  // MARK: Moving a pane

  /// Catches held bytes that a move drops, an unread control that a move makes live, and a placeholder
  /// that loses its declaration on a move. Each pane pops out to a new window, where its control
  /// stays inert and a save writes the same bytes.
  func testHeldBytesTravelWithAPaneToAnotherWindowAndStayInert() async throws {
    let unknown = try XCTUnwrap(unreadable["unknown exec member"])
    let cases = [
      ("unread", pane(1, control: unknown), unknown),
      ("placeholder", pane(1, control: readable, applet: Self.futureApplet), readable),
    ]

    for (label, moved, control) in cases {
      let fixture = try makeFixture()
      let controller = try restore(fixture, split(3, moved, pane(2, control: nil)))
      let id = NodeID(rawValue: 1)

      controller.popOutPane(id)

      let destination = try XCTUnwrap(fixture.windows.controllers.last)

      XCTAssertFalse(destination === controller, label)
      XCTAssertNil(destination.execAttachments[id], label)
      XCTAssertEqual(destination.control(of: id).access, .disconnected, label)
      XCTAssertTrue(try written(destination).contains(#""control":\#(control),"#), label)

      if label == "unread" { assertInert(destination, id, label) }
    }
  }

  /// Catches a move or a reopen that drops a readable control's bytes when its pane takes the
  /// declaration again. A move declares in the new window as a change made here, so the control
  /// must be carried after it. Each pane keeps its declaration, inert, and a save writes the bytes.
  func testAReadableControlKeepsItsBytesAndDeclarationThroughAMoveAndAReopen() async throws {
    let fixture = try makeFixture()
    let tree = split(
      3, pane(1, control: readable), split(4, pane(2, control: readable), pane(5, control: nil)))
    let controller = try restore(fixture, tree)
    let moved = NodeID(rawValue: 1)

    controller.popOutPane(moved)

    let destination = try XCTUnwrap(fixture.windows.controllers.last)

    XCTAssertFalse(destination === controller)
    XCTAssertEqual(
      destination.execAttachments[moved]?.declaration.arguments, ["/bin/echo", "held"])
    XCTAssertNil(destination.execAttachments[moved]?.channel)
    XCTAssertTrue(try written(destination).contains(#""control":\#(readable),"#))

    // The reopen runs in the restored window, whose restorers rebuild the fixture. A popped
    // window here has none, so its reopen would build a placeholder.
    controller.paneArea.focus(NodeID(rawValue: 2))
    controller.dispatch(.close)

    let stayed = Set(controller.paneIDs)

    await controller.reopenClosed()

    let reopened = try XCTUnwrap(controller.paneIDs.first { !stayed.contains($0) })

    XCTAssertTrue(controller.paneArea.applet(for: reopened) is PathsFixture)
    XCTAssertEqual(
      controller.execAttachments[reopened]?.declaration.arguments, ["/bin/echo", "held"])
    XCTAssertNil(controller.execAttachments[reopened]?.channel)
    XCTAssertTrue(try written(controller).contains(#""control":\#(readable),"#))
  }

  /// Catches a saved mode that a move drops. A pane restored with a saved mode, and a pane the user
  /// enabled, each show that mode after a move as after the next launch, and neither is live.
  func testACarriedModeShowsOnThePaneAfterAMove() async throws {
    let fixture = try makeFixture()
    let saved = #"{"access" : "remote-controlled"}"#
    let controller = try restore(
      fixture, split(3, pane(1, control: saved), pane(2, control: nil)))

    controller.enableRemoteControl(NodeID(rawValue: 2))

    for id in [NodeID(rawValue: 1), NodeID(rawValue: 2)] {
      controller.popOutPane(id)

      let destination = try XCTUnwrap(fixture.windows.controllers.last)

      XCTAssertFalse(destination === controller)
      XCTAssertEqual(destination.control(of: id).access, .disconnected, "\(id)")
      XCTAssertEqual(mark(destination, id)?.savedIntent, .remoteControlled, "\(id)")
    }
  }

  // MARK: Closing and reopening a pane

  /// Catches held bytes that a close drops, an unread control that a reopen makes live, and a
  /// placeholder that loses its declaration through a close and a reopen.
  func testHeldBytesComeBackWithAReopenedPaneAndStayInert() async throws {
    let unknown = try XCTUnwrap(unreadable["unknown access"])
    let cases = [
      ("unread", pane(1, control: unknown), unknown),
      ("placeholder", pane(1, control: readable, applet: Self.futureApplet), readable),
    ]

    for (label, closed, control) in cases {
      let fixture = try makeFixture()
      let controller = try restore(fixture, split(3, closed, pane(2, control: nil)))

      controller.paneArea.focus(NodeID(rawValue: 1))
      controller.dispatch(.close)

      XCTAssertEqual(controller.paneIDs.count, 1, label)

      await controller.reopenClosed()

      let reopened = try XCTUnwrap(controller.paneIDs.first { $0 != NodeID(rawValue: 2) })

      XCTAssertNil(controller.execAttachments[reopened], label)
      XCTAssertEqual(controller.control(of: reopened).access, .disconnected, label)
      XCTAssertTrue(try written(controller).contains(#""control":\#(control),"#), label)

      if label == "unread" { assertInert(controller, reopened, label) }
    }
  }

  /// Catches a saved mode that a close drops, and a reopen that makes it live. The reopened pane
  /// shows the mode it had, as after the next launch, and stays disconnected.
  func testACarriedModeShowsOnThePaneAfterAReopen() async throws {
    let fixture = try makeFixture()
    let controller = try restore(
      fixture,
      split(3, pane(1, control: #"{"access" : "remote-controlled"}"#), pane(2, control: nil)))

    controller.paneArea.focus(NodeID(rawValue: 1))
    controller.dispatch(.close)
    await controller.reopenClosed()

    let reopened = try XCTUnwrap(controller.paneIDs.first { $0 != NodeID(rawValue: 2) })

    XCTAssertEqual(controller.control(of: reopened).access, .disconnected)
    XCTAssertEqual(mark(controller, reopened)?.savedIntent, .remoteControlled)
  }
}
