import AppKit
import AppletKit
import DirectoryTestSupport
import FileRouting
import LookupPool
import LookupTestSupport
import SourceAccess
import XCTest

@testable import DataViewerApplet
@testable import FileExplorerApplet
@testable import WindowKit

/// A clicked folder that another takes the place of after its check is never listed under the name
/// the user clicked. The helpers, the router, and the File Explorer are the real ones.
@MainActor
final class ClickedFolderTests: XCTestCase {
  /// How the folder at the clicked path is replaced between the check and the pane.
  private enum Swap: CaseIterable {
    case link, folder
  }

  private func fixture() throws -> (ViewerRoutingFixture, FolderLister) {
    let pool = liveLookupPool()
    let lister = FolderLister(looking: pool)
    let home = DirectoryResolver.testing().home
    let fixture = try ViewerRoutingFixture(
      look: HelperFileLooker.looker(over: pool), shown: HelperFileLooker.shown(over: pool),
      folders: { source in
        FileExplorerApplet(showing: source, home: home, lister: lister)
      })
    addTeardownBlock { @MainActor in fixture.cleanUp() }

    return (fixture, lister)
  }

  /// A folder to click and another to put in its place, each with one file of its own.
  private func folders() throws -> (clicked: URL, other: URL) {
    let root = URL(fileURLWithPath: try scratchFolder(self), isDirectory: true)
    let clicked = root.appending(path: "clicked")
    let other = root.appending(path: "other")

    for (folder, name) in [(clicked, "shown.txt"), (other, "secret.txt")] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
      try Data().write(to: folder.appending(path: name))
    }

    return (clicked, other)
  }

  private func replace(_ clicked: URL, with other: URL, by swap: Swap) {
    XCTAssertEqual(rename(clicked.path, clicked.path + ".moved"), 0)

    switch swap {
    case .link: XCTAssertEqual(symlink(other.path, clicked.path), 0)
    case .folder: XCTAssertEqual(rename(other.path, clicked.path), 0)
    }
  }

  private func click(
    _ folder: URL, in fixture: ViewerRoutingFixture, beforePane: @escaping @MainActor () -> Void
  ) async {
    let shown = ShownPath(path: folder.path, lifetime: LinkLifetime()) {
      beforePane()
      return true
    }

    await fixture.opener.openShown(shown, from: fixture.windows.launchAnchor())
  }

  private func explorer(in fixture: ViewerRoutingFixture) throws -> FileExplorerApplet {
    let applets = fixture.windows.controllers.flatMap { controller in
      controller.paneIDs.compactMap { controller.paneArea.applet(for: $0) }
    }

    return try XCTUnwrap(applets.compactMap { $0 as? FileExplorerApplet }.first)
  }

  private func names(_ applet: FileExplorerApplet) async -> [String] {
    await applet.settle()

    return applet.tab.listing?.entries.map(\.name) ?? []
  }

  /// The control for the tests below: a folder that stays is listed.
  func testAClickedFolderIsListed() async throws {
    let (fixture, _) = try fixture()
    let (clicked, _) = try folders()

    await click(clicked, in: fixture) {}

    let applet = try explorer(in: fixture)
    let listed = await names(applet)

    XCTAssertEqual(listed, ["shown.txt"])
  }

  /// Catches a clicked folder listed again by its path alone, where a link or another folder a
  /// program put there is shown under the name the user clicked.
  func testAClickedFolderThatWasReplacedShowsNothingOfTheOther() async throws {
    for swap in Swap.allCases {
      let (fixture, _) = try fixture()
      let (clicked, other) = try folders()

      await click(clicked, in: fixture) { self.replace(clicked, with: other, by: swap) }

      let applet = try explorer(in: fixture)
      var listed = await names(applet)

      XCTAssertEqual(listed, [], "\(swap)")

      // A reload reads the same path, and shows nothing of the other folder either.
      applet.tab.refresh(.event)
      listed = await names(applet)

      XCTAssertEqual(listed, [], "\(swap) after a reload")
    }
  }

  /// Catches the same for a folder that joins an explorer pane as a tab.
  func testAReplacedClickedFolderAddedAsATabShowsNothingOfTheOther() async throws {
    let (fixture, _) = try fixture()
    let (first, _) = try folders()
    let (clicked, other) = try folders()

    await click(first, in: fixture) {}
    let applet = try explorer(in: fixture)
    _ = await names(applet)

    await click(clicked, in: fixture) { self.replace(clicked, with: other, by: .link) }

    let listed = await names(applet)

    XCTAssertEqual(applet.publishedTabs.all.count, 2)
    XCTAssertEqual(listed, [])
  }

  /// Catches a clicked file opened again by its path because a large batch holds every place for a
  /// checked file, where another file put at the path is read under the name the user clicked.
  func testAClickedFileIsReadFromItsCheckWhenEveryPlaceIsTaken() async throws {
    let pool = liveLookupPool()
    let fixture = try ViewerRoutingFixture(
      look: HelperFileLooker.looker(over: pool), shown: HelperFileLooker.shown(over: pool),
      checkedFiles: CheckedFileBudget(limit: 0))
    addTeardownBlock { @MainActor in fixture.cleanUp() }

    let root = URL(fileURLWithPath: try scratchFolder(self), isDirectory: true)
    let clicked = root.appending(path: "rows.csv")
    let other = root.appending(path: "other.csv")
    try Data("n\nchecked\n".utf8).write(to: clicked)
    try Data("n\nsecret\n".utf8).write(to: other)

    await click(clicked, in: fixture) { XCTAssertEqual(rename(other.path, clicked.path), 0) }

    let applets = fixture.windows.controllers.flatMap { controller in
      controller.paneIDs.compactMap { controller.paneArea.applet(for: $0) }
    }
    let tab = try XCTUnwrap(applets.compactMap { $0 as? DataViewerApplet }.first).selected
    await tab.opening?.value

    let deadline = ContinuousClock.now + .seconds(20)

    while tab.session.phase != .loaded, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }

    XCTAssertEqual(tab.session.snapshot.text(row: 0, column: 0), "checked")
  }
}
