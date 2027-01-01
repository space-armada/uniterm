import Foundation
import RepoFiles
import XCTest

/// The entry in `docs/scripting.md` that says what the browser's two event readers do when their
/// time passes. `ScriptBrowserJanetTests` runs the helpers themselves. This holds the wording only.
/// It cannot prove the entry's sentences true, which a reviewer reads.
final class BrowserEventReaderDocsTests: XCTestCase {
  private func readerDocs() throws -> String {
    let whole = try String(
      contentsOf: RepoFile.file("docs/scripting.md"), encoding: .utf8)
    let start = try XCTUnwrap(
      whole.range(of: "`(browser/events pane tab &named :cursor)` makes a reader."),
      "the entry is gone")
    let rest = whole[start.upperBound...]
    let entry = rest[..<(rest.range(of: "\n- ")?.lowerBound ?? rest.endIndex)]

    return entry.replacingOccurrences(of: "\n  ", with: " ")
  }

  /// Catches docs that say `each-event` raises `:timeout`. It returns `:deadline` when its time
  /// passes, and only `wait-for` raises.
  func testTheDocsSayEachEventReturnsWhereWaitForRaises() throws {
    let docs = try readerDocs()

    XCTAssertTrue(
      docs.contains(
        "`wait-for` takes a deadline in milliseconds, and raises `:timeout` when it passes."),
      docs)
    XCTAssertTrue(
      docs.contains(
        "`each-event` takes `:deadline`, 30000 milliseconds when none is given, and returns "
          + "`:stopped` or `:deadline`."),
      docs)
    XCTAssertFalse(docs.contains("Each takes a deadline in milliseconds, and raises `:timeout`"))
  }
}
