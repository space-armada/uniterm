import AppKit
import TerminalTestSupport
import Theme
import XCTest

@testable import TerminalSurface

/// What a terminal's child gets from the base environment the engine is given. Each test runs a
/// program that dumps its whole environment, through the real engine and libghostty.
@MainActor
final class ChildEnvironmentTests: XCTestCase {
  private var sandbox: URL!
  private var engine: GhosttyTerminalEngine!
  private var pasteboard: NSPasteboard!
  private var window: NSWindow!
  private var sessions: [any TerminalSession] = []

  private static let sentinel = "uniterm-scrub-sentinel"

  override func setUp() async throws {
    continueAfterFailure = false
    _ = NSApplication.shared

    sandbox = FileManager.default.temporaryDirectory.appending(
      path: "uniterm-child-env-\(UUID().uuidString)", directoryHint: .isDirectory)
    for name in ["home", "work"] {
      try FileManager.default.createDirectory(
        at: sandbox.appending(path: name), withIntermediateDirectories: true)
    }

    pasteboard = NSPasteboard(name: NSPasteboard.Name("uniterm-test-\(UUID().uuidString)"))
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
  }

  override func tearDown() async throws {
    for session in sessions { session.close() }

    sessions = []
    engine = nil
    pasteboard.releaseGlobally()
    window.close()
    try? FileManager.default.removeItem(at: sandbox)
  }

  private func makeEngine(base: [String: String]) throws -> GhosttyTerminalEngine {
    try TestTerminal.makeEngine(
      configDirectory: sandbox.appending(path: "config"), home: sandbox.appending(path: "home"),
      base: BaseEnvironment(base), pasteboard: pasteboard)
  }

  private func dump(
    adding launchEnvironment: [String: String] = [:]
  ) async throws -> DumpedEnvironment {
    try await dumpChildEnvironment(
      of: engine, in: sandbox.appending(path: "work"), window: window,
      launchEnvironment: launchEnvironment, keep: { self.sessions.append($0) })
  }

  /// A base that holds every scrubbed name, and a name under each scrubbed prefix, each set to a
  /// sentinel. libghostty and uniterm set some `GHOSTTY_` names of their own in every child, so the
  /// check is on the sentinel, not on the name.
  private var baseWithScrubbedNames: [String: String] {
    var base = [
      "PATH": "/usr/bin:/bin", "HOME": sandbox.appending(path: "home").path,
      "UNITERM_TEST_KEPT_OUT": Self.sentinel,
    ]

    for name in InheritedEnvironment.names {
      base[name] = Self.sentinel
    }
    for prefix in InheritedEnvironment.prefixes {
      base["\(prefix)TEST_KEPT_OUT"] = Self.sentinel
    }
    for name in ["GHOSTTY_RESOURCES_DIR", "GHOSTTY_BIN_DIR", "GHOSTTY_SHELL_FEATURES"] {
      base[name] = Self.sentinel
    }

    return base
  }

  /// Catches a scrub list that no longer reaches a shell. With no process scrub, only the engine's
  /// filter over its base keeps these out, so a shell must see none of the sentinels.
  func testAShellSeesNoScrubbedVariableEvenWhenItsBaseHoldsThem() async throws {
    engine = try makeEngine(base: baseWithScrubbedNames)

    let child = try await dump()

    let leaked = child.strings.filter { $0.value.contains(Self.sentinel) }.keys.sorted()
    XCTAssertEqual(leaked, [], "scrubbed variables reached the shell")
    XCTAssertNotNil(child["PATH"], "the shell saw no environment")
  }

  /// Catches an engine that takes `PATH` from the process instead of its base, and one whose
  /// `GHOSTTY_BIN_DIR` or `PATH` stops reaching a shell or wins over a launch's own value.
  func testPathComesFromTheBaseAndALaunchsValuesWin() async throws {
    let basePath = "/nonexistent/base-bin:/usr/bin:/bin"
    var base = baseWithScrubbedNames
    base["PATH"] = basePath
    engine = try makeEngine(base: base)

    let plain = try await dump()
    XCTAssertEqual(plain["PATH"], basePath)
    XCTAssertEqual(plain["GHOSTTY_BIN_DIR"], TestTerminal.helper.path)

    let launched = try await dump(adding: [
      "PATH": "/nonexistent/launch-bin:/usr/bin:/bin", "GHOSTTY_BIN_DIR": "/nonexistent/launch",
    ])
    XCTAssertEqual(launched["PATH"], "/nonexistent/launch-bin:/usr/bin:/bin")
    XCTAssertEqual(launched["GHOSTTY_BIN_DIR"], "/nonexistent/launch")
  }
}
