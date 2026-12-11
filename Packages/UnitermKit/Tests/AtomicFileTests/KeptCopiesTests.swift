import Darwin
import Foundation
import XCTest

@testable import AtomicFile

/// The kept-aside copies both stores share. The stores' own tests cover the numbering and the
/// rename of older copies. These cover the two refusals no store test can reach.
final class KeptCopiesTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent(
      "kept-copies-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: folder)
  }

  private func plant(_ name: String, _ text: String) throws -> URL {
    let url = folder.appendingPathComponent(name)
    try Data(text.utf8).write(to: url)

    return url
  }

  /// Catches a move that replaces a copy whose name is taken. The stores number above every copy,
  /// so only a file that appears between the listing and the move reaches this.
  func testTheMoveNeverReplacesAFileThatIsThere() throws {
    let source = try plant("source.json", "new")
    let taken = try plant("policy.kept-1.json", "old")

    XCTAssertEqual(KeptCopies.renameExclusive(source, to: taken), EEXIST)
    XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "new")
    XCTAssertEqual(try String(contentsOf: taken, encoding: .utf8), "old")
  }

  /// Catches a trap on a damaged name whose index is the largest `Int`, since no index is above it.
  /// The copy takes the first free name instead, and the damaged one stays.
  func testACopyNamedAtTheTopOfIntDoesNotStopTheNextKeep() throws {
    let top = try plant("policy.kept-\(Int.max).json", "top")
    let source = try plant("policy.json", "damaged")

    let kept = try KeptCopies(directory: folder, base: "policy").keep(source)

    XCTAssertEqual(kept.lastPathComponent, "policy.kept-1.json")
    XCTAssertEqual(try String(contentsOf: kept, encoding: .utf8), "damaged")
    XCTAssertEqual(try String(contentsOf: top, encoding: .utf8), "top")
  }
}
