import Foundation
import LogTestSupport
import OSLog
import XCTest

@testable import BrowserModel

/// The notice for an HSTS file kept aside, read back from the unified log store. No screen shows
/// it, so the log line is the notice. `make test-package` runs this class in a test process of its
/// own, so the main run's log volume cannot quarantine it.
@MainActor
final class HSTSFileLogStoreTests: XCTestCase {
  /// Catches a file kept aside with no notice, or a notice that hides where the copy went. A file
  /// that is not JSON goes aside, and one error line names the copy and the reason. It cannot show
  /// that a person ever reads the log. Its reads cost 1 to 3 s.
  func testAFileKeptAsideLogsWhereTheCopyWentAndWhy() async throws {
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "uniterm-hsts-log-\(UUID().uuidString)", directoryHint: .isDirectory)

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let file = folder.appending(path: HSTSStore.fileName)

    try Data("not json".utf8).write(to: file)

    let since = Date()
    let store = HSTSStore(file: file)

    await store.finishSaves()

    let copy = folder.appending(path: "hsts.kept-1.json").path
    let logged = try OwnLog.entries(category: "hsts", since: since) { read in
      read.contains { $0.composedMessage.contains(copy) }
    }

    let notices = logged.filter { $0.composedMessage.contains(copy) }

    XCTAssertEqual(notices.map(\.level), [.error])
    XCTAssertTrue(
      notices.first?.composedMessage.contains("not a JSON object") == true,
      "the notice did not say why: \(notices.map(\.composedMessage))")
  }

  /// Catches a notice that copies the file's bytes into the unified log, which outlives Clear
  /// Website Data. A damaged version names a host, and the notice must not hold it.
  func testTheNoticeForABadVersionHoldsNoneOfTheFilesBytes() async throws {
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "uniterm-hsts-log-\(UUID().uuidString)", directoryHint: .isDirectory)

    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }

    let file = folder.appending(path: HSTSStore.fileName)

    try Data(#"{"version":"visited.example","list":{"entries":[]}}"#.utf8).write(to: file)

    let since = Date()
    let store = HSTSStore(file: file)

    await store.finishSaves()

    let copy = folder.appending(path: "hsts.kept-1.json").path
    let logged = try OwnLog.entries(category: "hsts", since: since) { read in
      read.contains { $0.composedMessage.contains(copy) }
    }

    XCTAssertTrue(logged.contains { $0.composedMessage.contains(copy) }, "no notice was logged")
    XCTAssertFalse(
      logged.contains { $0.composedMessage.contains("visited") },
      "the notice holds the file's bytes: \(logged.map(\.composedMessage))")
  }
}
