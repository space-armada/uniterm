import AppKit
import AppletKit
import FileRouting
import XCTest

@testable import WindowKit

/// A call that answers only when the test says, as a look at a drive that stopped answering does.
@MainActor
private final class HeldCalls<Value: Sendable> {
  private(set) var asked: [(file: String, again: Bool)] = []

  /// The files whose call was withdrawn before it answered.
  private(set) var withdrawn: [String] = []

  private var waiting: [AsyncStream<Value>.Continuation] = []

  func answer(for file: URL, again: Bool = false) async -> Value? {
    let (answers, answer) = AsyncStream.makeStream(of: Value.self)
    asked.append((file.lastPathComponent, again))
    waiting.append(answer)

    for await value in answers { return value }

    withdrawn.append(file.lastPathComponent)

    return nil
  }

  func give(_ value: Value) {
    let next = waiting.removeFirst()
    next.yield(value)
    next.finish()
  }

  func giveIfAsked(_ value: Value) {
    if !waiting.isEmpty { give(value) }
  }
}

@MainActor
private final class Outcomes: AppletOutcomeRoute {
  private(set) var texts: [String] = []

  func deliver(_ notice: AppletNotice) {
    texts.append(notice.text)
  }
}

/// A router whose looks and Finder reveals answer only when told to, so no drive, Finder, or clock
/// is involved.
@MainActor
private final class RevealFixture {
  let routing: RoutingFixture
  let window: MainWindowController
  let looks = HeldCalls<RevealLook>()
  let finder = HeldCalls<FinderReveal>()

  /// The clock of the watch on a running reveal. Each tick passes only when a test gives it.
  let ticks = HeldCalls<Bool>()
  let outcomes = Outcomes()

  var isPatienceOver = false
  var isActive = true
  var secondsSinceKey: TimeInterval = 1000
  private(set) var opener: RoutedOpener!

  init() throws {
    routing = try RoutingFixture()
    window = try routing.windows.open()

    let looks = looks
    let finder = finder
    let ticks = ticks
    opener = RoutedOpener(
      windows: routing.windows, declarations: [], factories: [:],
      look: { _, _ in .refused(.nothingThere) },
      lookForReveal: { file, again in
        await looks.answer(for: file, again: again) ?? .missing
      },
      showInFinder: { file in await finder.answer(for: file) ?? .shown },
      isAppActive: { [weak self] in self?.isActive ?? false },
      revealTick: { _ = await ticks.answer(for: URL(fileURLWithPath: "/tick")) },
      patience: { [weak self] in
        while !Task.isCancelled {
          if await self?.isPatienceOver ?? true { return }

          try? await Task.sleep(for: .milliseconds(5))
        }
      },
      now: { 0 }, secondsSinceKey: { [weak self] in self?.secondsSinceKey ?? 0 },
      store: SavedChoiceStore(defaults: routing.defaults))
    routing.windows.routedOpener = opener
  }

  var waits: OpenWaits { window.openWaits }

  func file(_ name: String = "report.txt") -> URL {
    URL(fileURLWithPath: "/Volumes/slow/\(name)", isDirectory: false)
  }

  func reveal(_ name: String = "report.txt") {
    window.revealDownload(file(name), outcome: outcomes)
  }

  func button(_ identifier: String) -> NSButton? {
    func find(in view: NSView) -> NSButton? {
      if let button = view as? NSButton, button.accessibilityIdentifier() == identifier {
        return button
      }

      return view.subviews.lazy.compactMap(find).first
    }

    return find(in: window.contentController.openWaitBanner)
  }
}

@MainActor
final class RevealDownloadTests: XCTestCase {
  private func fixture() throws -> RevealFixture {
    let fixture = try RevealFixture()
    addTeardownBlock { @MainActor in fixture.routing.cleanUp() }

    return fixture
  }

  private func wait(
    _ what: String, until done: @MainActor () -> Bool, file: StaticString = #filePath,
    line: UInt = #line
  ) async throws {
    for _ in 0..<500 where !done() {
      try await Task.sleep(for: .milliseconds(10))
    }

    XCTAssertTrue(done(), what, file: file, line: line)
  }

  /// Makes one reveal wait past the patience, so it has its row.
  private func lateReveal(
    _ fixture: RevealFixture, _ name: String = "report.txt"
  ) async throws {
    fixture.isPatienceOver = true
    fixture.reveal(name)
    try await wait("the row shows") { fixture.waits.revealingText != nil }
  }

  /// Catches a reveal that waits for the look on the main thread, and a row for a look that
  /// answers at once.
  func testAnAnswerInTimeRevealsWithNoRow() async throws {
    let fixture = try fixture()

    fixture.reveal()

    try await wait("the look is asked") { fixture.looks.asked.count == 1 }
    XCTAssertEqual(fixture.finder.asked.count, 0)
    XCTAssertTrue(fixture.waits.isEmpty)

    // The patience has not run out, so what the user does meanwhile does not count.
    fixture.secondsSinceKey = 0
    fixture.looks.give(.there)

    try await wait("Finder is asked") { fixture.finder.asked.map(\.file) == ["report.txt"] }
    XCTAssertTrue(fixture.waits.isEmpty)
    XCTAssertTrue(fixture.window.contentController.openWaitBanner.isHidden)
  }

  /// Catches a Cancel of the download's row that also gives up a file that waits to open, and an
  /// answer after it that still brings Finder forward.
  func testTheRowNamesTheDownloadAndItsCancelStopsOnlyIt() async throws {
    let fixture = try fixture()
    var openCancelled = false
    _ = fixture.waits.add([(name: "notes.txt", drive: nil, cancel: { openCancelled = true })])

    try await lateReveal(fixture)

    XCTAssertEqual(
      fixture.waits.revealingText, "Still looking for the download \u{201C}report.txt\u{201D}.")
    XCTAssertEqual(fixture.waits.waitingText, "Still opening \u{201C}notes.txt\u{201D}.")

    try XCTUnwrap(fixture.button("reveal-wait-cancel")).performClick(nil)

    try await wait("the look is withdrawn") { fixture.looks.withdrawn == ["report.txt"] }
    XCTAssertNil(fixture.waits.revealingText)
    XCTAssertFalse(openCancelled)
    XCTAssertEqual(fixture.waits.waiting.count, 1)
    XCTAssertEqual(fixture.finder.asked.count, 0)
    XCTAssertEqual(fixture.outcomes.texts, [])

    try await lateReveal(fixture)
    try XCTUnwrap(fixture.button("open-wait-cancel")).performClick(nil)

    XCTAssertTrue(openCancelled)
    XCTAssertNotNil(fixture.waits.revealingText, "the opens' Cancel leaves the download")
  }

  func testALateAnswerWithTheUserStillThereRevealsIt() async throws {
    let fixture = try fixture()
    try await lateReveal(fixture)

    fixture.looks.give(.there)

    try await wait("Finder is asked") { fixture.finder.asked.count == 1 }
    fixture.finder.give(.shown)
    try await wait("the row goes") { fixture.waits.isEmpty }
  }

  /// Catches Finder brought over a user who pressed a key, moved to another pane, or switched to
  /// another app while the drive took its time.
  func testALateAnswerAfterTheUserMovedOnWaitsBehindAButton() async throws {
    let moves: [(String, @MainActor (RevealFixture) throws -> Void)] = [
      ("a key", { $0.secondsSinceKey = -1 }),
      ("another app", { $0.isActive = false }),
      (
        "another pane",
        { fixture in
          let area = fixture.window.paneArea
          let pane = try area.split(fixture.window.focusedPane, .row, adding: FakeApplet())
          area.focus(pane, keyboard: false)
        }
      ),
    ]

    for (what, move) in moves {
      let fixture = try fixture()
      try await lateReveal(fixture)

      try move(fixture)
      fixture.looks.give(.there)

      try await wait("\(what): it is offered") { fixture.waits.foundText != nil }
      XCTAssertEqual(
        fixture.waits.foundText, "The download \u{201C}report.txt\u{201D} was found.", what)
      XCTAssertNil(fixture.waits.revealingText, what)
      XCTAssertEqual(fixture.finder.asked.count, 0, what)

      // The press is the user's own, so the file is looked at again and then shown.
      fixture.isActive = true
      fixture.isPatienceOver = false
      fixture.secondsSinceKey = 1000
      try XCTUnwrap(fixture.button("reveal-wait-show")).performClick(nil)

      try await wait("\(what): it is looked for again") { fixture.looks.asked.count == 2 }
      fixture.looks.give(.there)
      try await wait("\(what): Finder is asked") { fixture.finder.asked.count == 1 }
      XCTAssertTrue(fixture.waits.isEmpty, what)
    }
  }

  /// Catches a Finder reveal held by a drive that stopped after the check, which would bring Finder
  /// over a user who has moved on once the drive answers.
  func testAHeldFinderRevealIsEndedOnceTheUserMovesOn() async throws {
    let moves: [(String, @MainActor (RevealFixture) -> Void)] = [
      ("a key", { $0.secondsSinceKey = -1 }),
      ("another app", { $0.isActive = false }),
    ]

    for (what, move) in moves {
      let fixture = try fixture()
      try await lateReveal(fixture)
      fixture.looks.give(.there)
      try await wait("\(what): Finder is asked") { fixture.finder.asked.count == 1 }

      move(fixture)

      try await wait("\(what): the reveal is ended") {
        fixture.ticks.giveIfAsked(true)

        return fixture.finder.withdrawn == ["report.txt"]
      }
      try await wait("\(what): it is offered") { fixture.waits.foundText != nil }
      let offered = try XCTUnwrap(fixture.waits.foundText, what)
      XCTAssertEqual(offered, "The download \u{201C}report.txt\u{201D} was found.", what)
      XCTAssertNil(fixture.waits.revealingText, what)
      XCTAssertNotNil(fixture.button("reveal-wait-show"), what)
      XCTAssertEqual(fixture.outcomes.texts, [], what)
      XCTAssertEqual(fixture.looks.asked.count, 1, "\(what): nothing asks again by itself")

      fixture.isActive = true
      fixture.isPatienceOver = false
      fixture.secondsSinceKey = 1000
      try XCTUnwrap(fixture.button("reveal-wait-show")).performClick(nil)

      try await wait("\(what): it is looked for again") { fixture.looks.asked.count == 2 }
      fixture.looks.give(.there)
      try await wait("\(what): Finder is asked again") { fixture.finder.asked.count == 2 }
    }
  }

  /// Catches a reveal that worked told as one the user moved on from. `open` brings Finder forward
  /// a moment before it ends, so uniterm is then no longer the active app.
  func testARevealThatEndsAsTheAppResignsIsNotOffered() async throws {
    let fixture = try fixture()
    try await lateReveal(fixture)
    fixture.looks.give(.there)
    try await wait("Finder is asked") { fixture.finder.asked.count == 1 }

    try await wait("the watch waits") { fixture.ticks.asked.count == 1 }
    fixture.ticks.give(true)
    try await wait("the user is still there") { fixture.ticks.asked.count == 2 }
    fixture.isActive = false
    fixture.ticks.give(true)
    try await wait("one look away is not enough") { fixture.ticks.asked.count == 3 }
    fixture.finder.give(.shown)

    try await wait("the row goes") { fixture.waits.isEmpty }
    XCTAssertEqual(fixture.finder.withdrawn, [])
  }

  /// Catches a reveal stuck on a drive that stopped after the check, which the user cannot end.
  func testCancelEndsAFinderRevealThatTakesLong() async throws {
    let fixture = try fixture()
    fixture.reveal()
    try await wait("the look is asked") { fixture.looks.asked.count == 1 }
    fixture.looks.give(.there)
    try await wait("Finder is asked") { fixture.finder.asked.count == 1 }

    fixture.isPatienceOver = true
    try await wait("the row shows") { fixture.waits.revealingText != nil }
    fixture.waits.cancelReveals()

    try await wait("the reveal is ended") { fixture.finder.withdrawn == ["report.txt"] }
    XCTAssertTrue(fixture.waits.isEmpty)
    XCTAssertEqual(fixture.outcomes.texts, [])
  }

  func testAMissingFileIsSaidToBeMovedOrDeleted() async throws {
    let fixture = try fixture()
    fixture.reveal()
    try await wait("the look is asked") { fixture.looks.asked.count == 1 }

    fixture.looks.give(.missing)

    try await wait("it is said") {
      fixture.outcomes.texts == ["Could not show report.txt. It was moved or deleted."]
    }
    XCTAssertTrue(fixture.waits.isEmpty)
    XCTAssertEqual(fixture.finder.asked.count, 0)
  }

  /// Catches a check that failed told as a missing file, or with no way to ask again.
  func testAFailedCheckStaysWithTryAgain() async throws {
    let fixture = try fixture()
    fixture.reveal()
    try await wait("the look is asked") { fixture.looks.asked.count == 1 }

    fixture.looks.give(.unchecked("The drive is not answering."))

    try await wait("it is said") { fixture.waits.unrevealedText != nil }
    XCTAssertEqual(
      fixture.waits.unrevealedText,
      "The download \u{201C}report.txt\u{201D} could not be checked. The drive is not answering.")
    XCTAssertEqual(fixture.outcomes.texts, [])
    XCTAssertEqual(fixture.looks.asked.count, 1, "nothing asks again by itself")

    try XCTUnwrap(fixture.button("reveal-wait-retry")).performClick(nil)

    try await wait("it is asked again") { fixture.looks.asked.count == 2 }
    XCTAssertEqual(fixture.looks.asked.map(\.again), [false, true])
    XCTAssertTrue(fixture.waits.isEmpty)
  }

  func testASecondRequestForTheSameFileWaitsOnce() async throws {
    let fixture = try fixture()
    try await lateReveal(fixture)

    fixture.reveal()
    fixture.reveal("other.txt")

    try await wait("both have rows") { fixture.waits.shownRevealing.count == 2 }
    XCTAssertEqual(fixture.looks.asked.map(\.file), ["report.txt", "other.txt"])
    XCTAssertEqual(
      fixture.waits.revealingText,
      "Still looking for 2 downloads, including \u{201C}report.txt\u{201D}.")
  }

  func testWhatFinderCouldNotShowIsSaid() async throws {
    let fixture = try fixture()
    fixture.reveal()
    try await wait("the look is asked") { fixture.looks.asked.count == 1 }
    fixture.looks.give(.there)
    try await wait("Finder is asked") { fixture.finder.asked.count == 1 }

    fixture.finder.give(.failed("The file does not exist."))

    try await wait("it is said") {
      fixture.outcomes.texts == ["Could not show report.txt. The file does not exist."]
    }
  }

  /// Catches a notice that leaves with the pane that asked for it, before the user used it.
  func testTheNoticeStaysAfterItsPaneCloses() async throws {
    let fixture = try fixture()
    let applet = FakeApplet()
    let area = fixture.window.paneArea
    let pane = try area.split(fixture.window.focusedPane, .row, adding: applet)
    let host = try XCTUnwrap(applet.host)

    host.applet(applet, revealDownload: fixture.file())
    try await wait("the look is asked") { fixture.looks.asked.count == 1 }
    fixture.window.closePane(pane, appletEnded: false)
    fixture.looks.give(.unchecked("The drive is not answering."))

    try await wait("it is said") { fixture.waits.unrevealedText != nil }
    XCTAssertFalse(fixture.window.contentController.openWaitBanner.isHidden)

    fixture.waits.retryReveals()
    try await wait("it is asked again") { fixture.looks.asked.count == 2 }
    fixture.looks.give(.there)
    try await wait("Finder is asked") { fixture.finder.asked.count == 1 }
  }

  func testClosingTheWindowWithdrawsTheLook() async throws {
    let fixture = try fixture()
    fixture.reveal()
    try await wait("the look is asked") { fixture.looks.asked.count == 1 }

    fixture.window.window?.close()

    try await wait("the look is withdrawn") { fixture.looks.withdrawn == ["report.txt"] }
    XCTAssertEqual(fixture.finder.asked.count, 0)
  }
}
