import AppKit
import AppletKit
import PasteboardWrite
import XCTest

@testable import WindowKit

/// Holds a render until the test releases it, so the test decides the order renders finish in.
private actor Gate {
  private var open: Set<String> = []
  private var waiting: [String: CheckedContinuation<Void, Never>] = [:]

  func wait(for key: String) async {
    if open.contains(key) { return }

    await withCheckedContinuation { waiting[key] = $0 }
  }

  func release(_ key: String) {
    open.insert(key)
    waiting.removeValue(forKey: key)?.resume()
  }
}

/// Records which thread encoded it.
private struct ThreadProbe: Equatable, Sendable, Encodable {
  static let encodedOnMain = LockedFlag()

  func encode(to encoder: any Encoder) throws {
    Self.encodedOnMain.set(Thread.isMainThread)

    var container = encoder.singleValueContainer()

    try container.encode("probe")
  }
}

private final class LockedFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var seen: Bool?

  func set(_ value: Bool) {
    lock.lock()
    defer { lock.unlock() }
    seen = value
  }

  var value: Bool? {
    lock.lock()
    defer { lock.unlock() }
    return seen
  }
}

@MainActor
final class InspectorCopierTests: XCTestCase {
  private var board: NSPasteboard!

  override func setUp() async throws {
    let board = NSPasteboard(name: NSPasteboard.Name("uniterm-test-\(UUID().uuidString)"))

    self.board = board
    addTeardownBlock { board.releaseGlobally() }
  }

  private func copier(gate: Gate) -> InspectorCopier {
    InspectorCopier(
      pasteboard: board,
      render: { value in
        guard case .text(let key) = value else { return nil }

        await gate.wait(for: key)

        return "copied \(key)"
      })
  }

  /// Catches an older Copy that finishes after a newer one and writes over it. Two presses run, the
  /// second finishes first and writes, and the first finishing later writes nothing.
  func testOnlyTheLatestCopyWrites() async {
    let gate = Gate()
    let copier = copier(gate: gate)

    let first = copier.copy(.text("A"))
    let second = copier.copy(.text("B"))

    await gate.release("B")
    await second.value
    XCTAssertEqual(board.string(forType: .string), "copied B")

    await gate.release("A")
    await first.value

    XCTAssertEqual(board.string(forType: .string), "copied B")
    XCTAssertEqual(copier.written, 1)
    XCTAssertEqual(copier.dropped, 1)
  }

  /// Catches a Copy that overwrites what the user copied after pressing it. Something else writes
  /// the pasteboard while the encode runs, and the late Copy writes nothing.
  func testACopyThatFinishesAfterThePasteboardChangedWritesNothing() async {
    let gate = Gate()
    let copier = copier(gate: gate)

    let pending = copier.copy(.text("A"))

    board.clearContents()
    board.setString("the user's own copy", forType: .string)

    await gate.release("A")
    await pending.value

    XCTAssertEqual(board.string(forType: .string), "the user's own copy")
    XCTAssertEqual(copier.written, 0)
  }

  /// Catches a Copy that never writes after an earlier one did: each press reads the change count
  /// afresh, so a press made after another Copy's write still writes.
  func testASecondPressAfterAWriteStillWrites() async {
    let gate = Gate()
    let copier = copier(gate: gate)

    await gate.release("A")
    await gate.release("B")

    await copier.copy(.text("A")).value
    await copier.copy(.text("B")).value

    XCTAssertEqual(board.string(forType: .string), "copied B")
    XCTAssertEqual(copier.written, 2)
  }

  /// Catches an encode of the undo-only part on the main thread. The default render makes the
  /// text on a background task, and the part is the value's own encoding, whole and uncapped.
  func testTheDefaultRenderEncodesOffTheMainThread() async {
    let copier = InspectorCopier(pasteboard: board)
    let state = AppletUndoState(ThreadProbe())

    await copier.copy(.undo(state)).value

    XCTAssertEqual(board.string(forType: .string), "\"probe\"")
    XCTAssertEqual(ThreadProbe.encodedOnMain.value, false)
  }

  /// Catches a Copy that returns the drawn form. It is the full raw value, and it never reaches the
  /// general pasteboard in a test.
  func testTheCopiedTextIsTheRawValue() {
    XCTAssertEqual(InspectorCopier.text(of: .text("a\u{202E}\nb")), "a\u{202E}\nb")
    XCTAssertEqual(
      InspectorCopier.text(of: .json(.array([.string("x\ny")]))), "[\n  \"x\\ny\"\n]")
    XCTAssertEqual(InspectorCopier.text(of: .bytes(Data([0xFF, 0x41]))), "ff 41")
    XCTAssertEqual(InspectorCopier.text(of: .bytes(Data("hi".utf8))), "hi")
  }

  /// Catches a Copy that counts a failed write as written and says nothing, and one that gives the
  /// same words when another program took the clipboard.
  func testAFailedWriteIsReportedByItsCause() async {
    var said: [String] = []
    let copier = InspectorCopier(pasteboard: board, report: { said.append($0) })

    copier.textWriter.setString = { _, _ in false }
    await copier.copy(.text("A")).value

    copier.textWriter.setString = { _, board in
      board.clearContents()
      board.setString("another program's", forType: .string)
      return false
    }
    await copier.copy(.text("B")).value

    XCTAssertEqual(
      said,
      [
        "The value could not be copied.",
        "Nothing was copied. The clipboard changed while the value was being copied.",
      ])
    XCTAssertEqual(copier.written, 0)
    XCTAssertEqual(board.string(forType: .string), "another program's")
  }

  /// Catches a Copy of a value with no JSON form that ends with no word, or that empties the
  /// clipboard and counts as written. A number that is not finite has none. The default render
  /// runs, and a press that a later one replaced stays silent.
  func testAValueThatCannotBeEncodedIsReportedAndNothingIsWritten() async {
    var said: [String] = []
    let copier = InspectorCopier(pasteboard: board, report: { said.append($0) })
    let refused = "The value could not be copied. It could not be written as JSON."

    board.clearContents()
    board.setString("the user's own copy", forType: .string)

    await copier.copy(.undo(AppletUndoState(Double.nan))).value
    XCTAssertEqual(said, [refused])

    await copier.copy(.json(.array([.number(.infinity)]))).value
    XCTAssertEqual(said, [refused, refused])

    XCTAssertEqual(board.string(forType: .string), "the user's own copy")
    XCTAssertEqual(copier.written, 0)

    let replaced = copier.copy(.undo(AppletUndoState(Double.nan)))
    let latest = copier.copy(.text("B"))

    await replaced.value
    await latest.value

    XCTAssertEqual(said, [refused, refused])
    XCTAssertEqual(board.string(forType: .string), "B")
  }

  /// Catches a Copy dropped with no word because the clipboard changed while its text was made,
  /// and one that speaks for a press a later press replaced.
  func testADropForAChangedClipboardIsReportedAndASupersededPressIsNot() async {
    let gate = Gate()
    var said: [String] = []
    let copier = InspectorCopier(
      pasteboard: board,
      render: { value in
        guard case .text(let key) = value else { return nil }

        await gate.wait(for: key)

        return "copied \(key)"
      }, report: { said.append($0) })

    let first = copier.copy(.text("A"))
    let second = copier.copy(.text("B"))

    await gate.release("A")
    await first.value

    XCTAssertEqual(said, [])

    board.clearContents()
    board.setString("the user's own copy", forType: .string)
    await gate.release("B")
    await second.value

    XCTAssertEqual(
      said, ["Nothing was copied. The clipboard changed while the value was being read."])
    XCTAssertEqual(board.string(forType: .string), "the user's own copy")
  }
}
