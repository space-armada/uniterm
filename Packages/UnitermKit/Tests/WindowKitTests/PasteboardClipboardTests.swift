import AppKit
import PasteboardWrite
import XCTest

@testable import WindowKit

@MainActor
final class PasteboardClipboardTests: XCTestCase {
  /// Catches a write that answers as written when it failed, or that cannot tell a failure from
  /// another program's write.
  func testAWriteSaysWhetherItLanded() async {
    let board = NSPasteboard(name: NSPasteboard.Name("uniterm-test-\(UUID().uuidString)"))
    addTeardownBlock { board.releaseGlobally() }

    let clipboard = PasteboardClipboard(pasteboard: board)

    XCTAssertEqual(clipboard.writeText("first"), .written)

    let landed = await clipboard.readText()

    XCTAssertEqual(landed, "first")

    clipboard.textWriter.setString = { _, _ in false }
    XCTAssertEqual(clipboard.writeText("second"), .failed)

    clipboard.textWriter.setString = { _, board in
      board.clearContents()
      return false
    }
    XCTAssertEqual(clipboard.writeText("third"), .takenByAnotherProgram)
  }
}
