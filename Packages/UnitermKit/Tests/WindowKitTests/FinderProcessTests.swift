import XCTest

@testable import WindowKit

/// What uniterm runs in place of AppKit's reveal. A script stands for `/usr/bin/open`, so no test
/// drives Finder.
final class FinderProcessTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
      .appendingPathComponent("uniterm-finder-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: folder)
  }

  private func script(_ body: String) throws -> URL {
    let url = folder.appendingPathComponent("open", isDirectory: false)
    try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)

    return url
  }

  /// Catches a path that passes through a shell, is split at a space, or is read as an option.
  func testThePathIsOneArgumentAfterTheOptions() async throws {
    let log = folder.appendingPathComponent("arguments", isDirectory: false)
    let tool = try script("printf '%s\\n' \"$@\" > '\(log.path)'")
    let file = URL(fileURLWithPath: "/tmp/-a name; $(true) *.txt", isDirectory: false)

    let result = await FinderProcess.revealer(running: tool)(file)

    XCTAssertEqual(result, .shown)
    XCTAssertEqual(
      try String(contentsOf: log, encoding: .utf8), "-R\n--\n/tmp/-a name; $(true) *.txt\n")
  }

  func testAFailureCarriesWhatTheSystemSaid() async throws {
    let tool = try script("echo 'The file does not exist.' >&2; exit 1")

    let result = await FinderProcess.revealer(running: tool)(
      URL(fileURLWithPath: "/tmp/gone", isDirectory: false))

    XCTAssertEqual(result, .failed("The file does not exist."))
  }

  /// Catches a Cancel that leaves the process running, or waits for it to end by itself. The process
  /// ignores the polite signal, as a child may inherit that, and must end all the same.
  func testACancelEndsTheProcess() async throws {
    let started = folder.appendingPathComponent("started", isDirectory: false)
    let tool = try script("trap '' TERM; echo $$ > '\(started.path)'; exec /bin/sleep 600")
    let reveal = FinderProcess.revealer(running: tool)
    let task = Task { await reveal(URL(fileURLWithPath: "/tmp/x", isDirectory: false)) }

    var pid: pid_t = 0

    for _ in 0..<500 where pid == 0 {
      try await Task.sleep(for: .milliseconds(10))
      let text = (try? String(contentsOf: started, encoding: .utf8)) ?? ""
      pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    XCTAssertNotEqual(pid, 0, "the process started")
    task.cancel()
    _ = await task.value

    for _ in 0..<500 where kill(pid, 0) == 0 {
      try await Task.sleep(for: .milliseconds(10))
    }

    XCTAssertNotEqual(kill(pid, 0), 0, "the process ended")
  }
}
