import AppKit
import DirectoryTestSupport
import XCTest

@testable import TerminalSurface

/// Checks of what libghostty reads from the process environment, each run in a test process of
/// its own.
///
/// libghostty starts once per process and keeps what it read at that start. So a check of the start
/// must control the environment its process launched with. Each test here runs one probe from
/// `GhosttyStartProbes` in a fresh `xctest` process, with an environment the test sets at spawn.
/// The probe makes its own assertions. The test asserts that the probe ran to its end and exited
/// cleanly. A probe that crashes shows here as its exit status and its output, and it never ends
/// this process.
///
/// Each test gives all its probes one deadline, well under the package suite's per-test limit of
/// 120 seconds. So a hung probe is ended and reported here before the suite's watcher would abort
/// the whole test process. Inside a probe, each program gets `GhosttyStartProbes.programWait`,
/// and a probe runs at most three, which keeps a probe's own waits well under the deadline.
final class GhosttyStartTests: XCTestCase {
  private static let budget = Duration.seconds(80)

  /// Catches libghostty keeping a slice of libc's `environ`, counted at its start. Removing a
  /// variable that was present at launch shifts that array, so the slice then ends in a null entry,
  /// and the next read of libghostty's environment crashes. Each engine reads it as its config
  /// loads, and each new shell reads it again.
  ///
  /// This is the one test that edits a process environment after libghostty has started. It edits
  /// only the probe's own process.
  func testRemovingALaunchVariableAfterAnEngineStartedLeavesLaterEnginesWorking() async throws {
    let run = try await ProbeRun.run(
      "RemovingALaunchVariableAfterTheStart",
      environment: [GhosttyStartProbes.launchVariable: "present"], by: .now + Self.budget)

    run.assertPassed()
  }

  /// Catches a surface given a base that still starts its child from libghostty's copy of the
  /// process, and a base that skips libghostty's own work: its removals with the Xcode marker,
  /// its `TERM`, its resources variable, and the launch's variables applied last.
  func testASurfaceGivenABaseStartsItsChildFromThatBase() async throws {
    let run = try await ProbeRun.run(
      "ABase", environment: [GhosttyStartProbes.launchVariable: "present"],
      by: .now + Self.budget)

    run.assertPassed()
  }

  /// Catches a start that drops the given resources directory, or lets an inherited
  /// `GHOSTTY_RESOURCES_DIR` win over it.
  func testTheStartUsesTheGivenResourcesDirectoryOverAnInheritedOne() async throws {
    let run = try await ProbeRun.run(
      "TheGivenResourcesDirectory",
      environment: ["GHOSTTY_RESOURCES_DIR": GhosttyStartProbes.inheritedResources],
      by: .now + Self.budget)

    run.assertPassed()
  }

  /// Catches a start that reads a scrubbed variable from the process: a `GHOSTTY_LOG` that turns on
  /// libghostty's log, a `GHOSTTY_MAC_LAUNCH_SOURCE` that makes it take the process as started from
  /// the desktop and drop `LANGUAGE`, or a stale `GHOSTTY_RESOURCES_DIR`. Also catches a copy taken
  /// before libghostty settles `LANG`. A second run without the scrub list shows each check can
  /// see what it looks for.
  func testTheStartIgnoresInheritedGhosttyVariables() async throws {
    let logLine = "ghostty version="
    let deadline = ContinuousClock.now + Self.budget

    let scrubbed = try await ProbeRun.run(
      "InheritedGhosttyVariablesScrubbed",
      environment: GhosttyStartProbes.inheritedGhosttyEnvironment, removing: ["LANG"],
      by: deadline)
    scrubbed.assertPassed()
    XCTAssertFalse(scrubbed.errors.contains(logLine), "libghostty read GHOSTTY_LOG")

    let read = try await ProbeRun.run(
      "InheritedGhosttyVariablesRead",
      environment: GhosttyStartProbes.inheritedGhosttyEnvironment, removing: ["LANG"],
      by: deadline)
    read.assertPassed()
    XCTAssertTrue(read.errors.contains(logLine), "GHOSTTY_LOG never turns on libghostty's log")
  }
}

/// One probe run in an `xctest` process of its own.
private struct ProbeRun {
  var status: Int32
  var reason: Process.TerminationReason
  var output: String
  var errors: String
  var finished: Bool

  /// Runs the named probe of `GhosttyStartProbes` and waits for its process to end, ending it at
  /// `deadline`. The probe inherits this process's environment without any `GHOSTTY_` variable and
  /// without the names in `removing`. Then `environment` is added.
  ///
  /// libghostty's crash reporter keeps its files under `XDG_STATE_HOME` and `HOME`. Both point
  /// into the probe's folder, so a probe never writes to the user's own. `XDG_CACHE_HOME` is
  /// removed, since a set value sends the reporter's cache to the user's Library caches folder.
  static func run(
    _ probe: String, environment: [String: String], removing: Set<String> = [],
    by deadline: ContinuousClock.Instant
  ) async throws -> ProbeRun {
    let runner = try XCTUnwrap(Bundle.main.executableURL, "the test runner has no executable")
    XCTAssertEqual(
      runner.lastPathComponent, "xctest",
      "the probes run under xctest, and this process is \(runner)")

    let bundle = try XCTUnwrap(
      Bundle.allBundles.first { $0.bundlePath.hasSuffix(".xctest") }, "no test bundle is loaded")

    let directory = FileManager.default.temporaryDirectory.appending(
      path: "uniterm-probe-\(UUID().uuidString)", directoryHint: .isDirectory)
    for name in ["state", "process-home"] {
      try FileManager.default.createDirectory(
        at: directory.appending(path: name), withIntermediateDirectories: true)
    }
    defer { try? FileManager.default.removeItem(at: directory) }

    var childEnvironment = ProcessInfo.processInfo.environment.filter {
      !$0.key.hasPrefix("GHOSTTY_") && !removing.contains($0.key) && $0.key != "XDG_CACHE_HOME"
    }
    childEnvironment["XDG_STATE_HOME"] = directory.appending(path: "state").path
    childEnvironment["HOME"] = directory.appending(path: "process-home").path
    childEnvironment.merge(environment) { $1 }
    childEnvironment[GhosttyStartProbes.probeVariable] = probe
    childEnvironment[GhosttyStartProbes.directoryVariable] = directory.path

    let outputFile = directory.appending(path: "stdout")
    let errorFile = directory.appending(path: "stderr")
    FileManager.default.createFile(atPath: outputFile.path, contents: nil)
    FileManager.default.createFile(atPath: errorFile.path, contents: nil)

    let process = Process()
    process.executableURL = runner
    process.arguments = [
      "-XCTest", "TerminalSurfaceTests.GhosttyStartProbes/test\(probe)", bundle.bundlePath,
    ]
    process.environment = childEnvironment
    process.standardOutput = try FileHandle(forWritingTo: outputFile)
    process.standardError = try FileHandle(forWritingTo: errorFile)
    let (ended, signal) = AsyncStream<Void>.makeStream()
    process.terminationHandler = { _ in signal.finish() }
    try process.run()

    if await !finishes(ended, by: deadline) {
      process.terminate()
      XCTFail("the probe \(probe) ran past its deadline and was ended")
    }
    process.waitUntilExit()

    return ProbeRun(
      status: process.terminationStatus, reason: process.terminationReason,
      output: (try? String(contentsOf: outputFile, encoding: .utf8)) ?? "",
      errors: (try? String(contentsOf: errorFile, encoding: .utf8)) ?? "",
      finished: FileManager.default.fileExists(
        atPath: directory.appending(path: GhosttyStartProbes.finishedFile).path))
  }

  func assertPassed(file: StaticString = #filePath, line: UInt = #line) {
    let ending =
      reason == .uncaughtSignal ? "was killed by signal \(status)" : "exited with status \(status)"

    XCTAssertTrue(
      reason == .exit && status == 0 && finished,
      "the probe \(ending), and \(finished ? "reached" : "did not reach") its end."
        + "\nstdout:\n\(output)\nstderr:\n\(errors)", file: file, line: line)
  }
}

/// True when `stream` finishes by `deadline`. The deadline is a timer, the one wait here that is
/// not a signal.
private func finishes(
  _ stream: AsyncStream<Void>, by deadline: ContinuousClock.Instant
) async -> Bool {
  await withTaskGroup(of: Bool.self) { group in
    group.addTask {
      for await _ in stream {}
      return !Task.isCancelled
    }
    group.addTask {
      try? await Task.sleep(until: deadline)
      return false
    }

    let first = await group.next() ?? false
    group.cancelAll()
    return first
  }
}

/// The probes `GhosttyStartTests` runs, one per process. In any other run each probe skips, so it
/// never starts libghostty in a shared test process.
@MainActor
final class GhosttyStartProbes: XCTestCase {
  /// Names the one probe this process runs.
  nonisolated static let probeVariable = "UNITERM_TEST_GHOSTTY_PROBE"

  /// The folder the probe works in. The parent test removes it.
  nonisolated static let directoryVariable = "UNITERM_TEST_GHOSTTY_PROBE_DIR"

  /// A file the probe writes as its last step, so the parent can tell a probe that ran from one
  /// that skipped.
  nonisolated static let finishedFile = "finished"

  /// A variable the parent puts in the probe's launch environment.
  nonisolated static let launchVariable = "UNITERM_TEST_AT_LAUNCH"

  /// How long a probe waits for one program to write its environment and exit.
  nonisolated static let programWait = Duration.seconds(10)

  private var directory: URL!
  private var resources: URL!
  private var helper: URL!
  private var pasteboard: NSPasteboard!
  private var window: NSWindow!
  private var engines: [GhosttyTerminalEngine] = []
  private var sessions: [any TerminalSession] = []
  private var dumps = 0

  /// Skips unless this process was started to run `probe`.
  private func enter(_ probe: String) throws {
    let environment = ProcessInfo.processInfo.environment

    try XCTSkipUnless(
      environment[Self.probeVariable] == probe, "runs only in a process GhosttyStartTests starts")

    continueAfterFailure = false
    _ = NSApplication.shared

    directory = URL(fileURLWithPath: try XCTUnwrap(environment[Self.directoryVariable]))
    for name in ["home", "work"] {
      try FileManager.default.createDirectory(
        at: directory.appending(path: name), withIntermediateDirectories: true)
    }

    let packageRoot = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    resources = packageRoot.appending(path: "Frameworks/GhosttyResources/ghostty")
    helper = packageRoot.deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Support/ghostty-bin", directoryHint: .isDirectory)

    pasteboard = NSPasteboard(name: NSPasteboard.Name("uniterm-test-\(UUID().uuidString)"))
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
  }

  /// Notes how far the probe got on stderr, so a probe that dies shows where.
  private func step(_ text: String) {
    FileHandle.standardError.write(Data("probe step: \(text)\n".utf8))
  }

  private func finish() throws {
    try Data().write(to: directory.appending(path: Self.finishedFile))
  }

  override func tearDown() async throws {
    for session in sessions {
      session.close()
    }
    sessions = []
    engines = []
    pasteboard?.releaseGlobally()
    window?.close()
  }

  /// An engine whose children start from libghostty's copy of the environment, unless a probe
  /// gives a base.
  private func makeEngine() throws -> GhosttyTerminalEngine {
    let engine = try GhosttyTerminalEngine(
      configStore: TerminalConfigStore(
        directory: directory.appending(path: "config-\(engines.count)")),
      resourcesDirectory: resources, helperDirectory: helper, palette: .latte,
      pasteboard: pasteboard)
    engine.childBase = .libghosttyCopy
    engines.append(engine)

    return engine
  }

  /// Starts a program in a new session of `engine` that writes its whole environment to a file,
  /// and returns that environment.
  private func childEnvironment(
    of engine: GhosttyTerminalEngine, adding launchEnvironment: [String: String] = [:]
  ) async throws -> [String: String] {
    dumps += 1
    let file = directory.appending(path: "environment-\(dumps)")
    let partial = directory.appending(path: "environment-\(dumps).partial")

    let launch = TerminalLaunch.program(
      [
        "/bin/sh", "-c", "/usr/bin/env -0 > \"$0\" && /bin/mv \"$0\" \"$1\"", partial.path,
        file.path,
      ],
      workingDirectory: .testing(directory.appending(path: "work").path),
      fallbackDirectory: .testing(directory.appending(path: "home").path),
      environment: ["HOME": directory.appending(path: "home").path].merging(launchEnvironment) {
        $1
      })
    let session = try engine.makeSession(launch: launch, clipboardPolicy: .interactive)
    let (exited, signal) = AsyncStream<Void>.makeStream()
    session.onEvent = { event in
      if case .exited = event { signal.finish() }
    }
    sessions.append(session)
    session.view.frame = window.contentView!.bounds
    window.contentView!.addSubview(session.view)

    let ended = await finishes(exited, by: .now + Self.programWait)
    guard ended, FileManager.default.fileExists(atPath: file.path) else {
      XCTFail("the program in session \(dumps) \(ended ? "exited" : "ran on") with no environment")
      throw CancellationError()
    }

    let data = try Data(contentsOf: file)
    var environment: [String: String] = [:]
    for entry in data.split(separator: 0) {
      let text = String(decoding: entry, as: UTF8.self)
      guard let equals = text.firstIndex(of: "=") else { continue }

      environment[String(text[..<equals])] = String(text[text.index(after: equals)...])
    }

    return environment
  }

  func testRemovingALaunchVariableAfterTheStart() async throws {
    try enter("RemovingALaunchVariableAfterTheStart")

    let first = try makeEngine()
    step("started the first engine")

    let before = try await childEnvironment(of: first)
    step("started a shell in the first engine")
    XCTAssertEqual(before[Self.launchVariable], "present", "the variable was not there at launch")

    unsetenv(Self.launchVariable)
    step("removed the launch variable")

    let second = try makeEngine()
    step("started a second engine")

    _ = try await childEnvironment(of: second)
    step("started a shell in the second engine")

    _ = try await childEnvironment(of: first)

    try finish()
  }

  /// The variables libghostty removes from a child's environment when it holds the Xcode marker.
  /// `GHOSTTY_MAC_LAUNCH_SOURCE` goes whatever the marker says.
  nonisolated static let removedWithTheXcodeMarker = [
    "__XCODE_BUILT_PRODUCTS_DIR_PATHS", "__XPC_DYLD_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH",
    "DYLD_INSERT_LIBRARIES", "DYLD_LIBRARY_PATH", "LD_LIBRARY_PATH", "SECURITYSESSIONID",
    "XPC_SERVICE_NAME", "GHOSTTY_MAC_LAUNCH_SOURCE",
  ]

  /// The `DYLD_` variables cannot prove a removal on their own. macOS drops them as the child
  /// passes through the setuid `login`, so a shell never sees them either way. The probe's base
  /// without the Xcode marker checks that.
  nonisolated static let removalsAShellCanSee = removedWithTheXcodeMarker.filter {
    !$0.hasPrefix("DYLD_")
  }

  func testABase() async throws {
    try enter("ABase")

    let engine = try makeEngine()
    let home = directory.appending(path: "home").path

    let fromCopy = try await childEnvironment(of: engine)
    XCTAssertEqual(
      fromCopy[Self.launchVariable], "present",
      "a child given no base starts from libghostty's copy, which holds the launch variable")

    var base = [
      "PATH": "/usr/bin:/bin", "HOME": home, "TERM": "dumb", "LANGUAGE": "xx",
      "UNITERM_TEST_BASE_ONLY": "base", "UNITERM_TEST_REPLACED": "base",
    ]
    for name in Self.removedWithTheXcodeMarker {
      base[name] = "/nonexistent/\(name)"
    }
    engine.childBase = .given(base)

    let fromBase = try await childEnvironment(
      of: engine, adding: ["UNITERM_TEST_REPLACED": "launch"])
    XCTAssertEqual(fromBase["UNITERM_TEST_BASE_ONLY"], "base")
    XCTAssertNil(fromBase[Self.launchVariable], "the child read libghostty's copy, not the base")
    XCTAssertEqual(fromBase["UNITERM_TEST_REPLACED"], "launch", "the launch's variables come last")
    XCTAssertEqual(fromBase["TERM"], "xterm-ghostty", "libghostty sets TERM over the base's")
    XCTAssertEqual(fromBase["GHOSTTY_RESOURCES_DIR"], resources.path)
    XCTAssertEqual(fromBase["LANGUAGE"], "xx")
    for name in Self.removedWithTheXcodeMarker {
      XCTAssertNil(fromBase[name], "\(name) reached the child")
    }

    // Without the marker libghostty keeps them, so the removals above are libghostty's, not
    // something `login` or the shell does. The `XPC_SERVICE_NAME` a shell sees then is not the
    // base's value, so only its presence is checked.
    let unmarked = base.filter {
      $0.key != "__XCODE_BUILT_PRODUCTS_DIR_PATHS" && $0.key != "DYLD_INSERT_LIBRARIES"
    }
    engine.childBase = .given(unmarked)

    let fromUnmarked = try await childEnvironment(of: engine)
    for name in Self.removalsAShellCanSee
    where name != "__XCODE_BUILT_PRODUCTS_DIR_PATHS" && name != "GHOSTTY_MAC_LAUNCH_SOURCE" {
      XCTAssertNotNil(fromUnmarked[name], "\(name) never reaches a child")
    }
    for name in Self.removedWithTheXcodeMarker where name.hasPrefix("DYLD_") {
      XCTAssertNil(fromUnmarked[name], "\(name) reached a shell through login")
    }

    try finish()
  }

  func testTheGivenResourcesDirectory() async throws {
    try enter("TheGivenResourcesDirectory")

    XCTAssertEqual(
      GhosttyGlobal.start(resourcesDirectory: resources, scrubbedNames: [], scrubbedPrefixes: []),
      0)

    let child = try await childEnvironment(of: try makeEngine())
    XCTAssertEqual(child["GHOSTTY_RESOURCES_DIR"], resources.path)
    XCTAssertEqual(
      child["TERMINFO"], resources.deletingLastPathComponent().appending(path: "terminfo").path)

    try finish()
  }

  func testInheritedGhosttyVariablesScrubbed() async throws {
    try enter("InheritedGhosttyVariablesScrubbed")
    try await inheritedGhosttyVariables(scrubbed: true)
  }

  func testInheritedGhosttyVariablesRead() async throws {
    try enter("InheritedGhosttyVariablesRead")
    try await inheritedGhosttyVariables(scrubbed: false)
  }

  /// The process launched with `GHOSTTY_MAC_LAUNCH_SOURCE=app`, `GHOSTTY_LOG`, and
  /// `GHOSTTY_RESOURCES_DIR`, and with no `LANG`. A start given uniterm's scrub list reads none of
  /// the three. Without the list it reads each, which proves the checks can see them. The parent
  /// checks the log on stderr.
  ///
  /// The `LANG` check needs a system locale with both a language and a region, which libghostty
  /// turns into a `LANG` such as `en_US.UTF-8`.
  ///
  /// libghostty drops `LANGUAGE` from a child's environment only when it takes the process as
  /// started from the desktop. The `LANGUAGE` goes in a base, since libghostty sets its own in the
  /// process when it chooses a `LANG`.
  private func inheritedGhosttyVariables(scrubbed: Bool) async throws {
    let started = GhosttyGlobal.start(
      resourcesDirectory: nil,
      scrubbedNames: scrubbed ? Array(InheritedEnvironment.names) : [],
      scrubbedPrefixes: scrubbed ? InheritedEnvironment.prefixes : [])
    XCTAssertEqual(started, 0)

    let chosenLanguage = getenv("LANG").map { String(cString: $0) }
    let engine = try makeEngine()
    let child = try await childEnvironment(of: engine)

    engine.childBase = .given([
      "PATH": "/usr/bin:/bin", "HOME": directory.appending(path: "home").path,
      "LANGUAGE": Self.baseLanguage,
    ])
    let fromBase = try await childEnvironment(of: engine)

    if scrubbed {
      XCTAssertEqual(
        fromBase["LANGUAGE"], Self.baseLanguage,
        "libghostty took the process as started from the desktop")
      XCTAssertNotEqual(child["GHOSTTY_RESOURCES_DIR"], Self.inheritedResources)
    } else {
      XCTAssertNil(fromBase["LANGUAGE"], "libghostty did not read GHOSTTY_MAC_LAUNCH_SOURCE")
      XCTAssertEqual(child["GHOSTTY_RESOURCES_DIR"], Self.inheritedResources)
    }

    XCTAssertNotNil(chosenLanguage, "libghostty set no LANG at its start")
    XCTAssertEqual(
      child["LANG"], chosenLanguage, "libghostty's copy lacks the LANG it chose at its start")

    try finish()
  }

  nonisolated static let baseLanguage = "xx"
  nonisolated static let inheritedResources = "/nonexistent/other-ghostty"

  /// What a probe of inherited variables launches with.
  nonisolated static let inheritedGhosttyEnvironment = [
    "GHOSTTY_MAC_LAUNCH_SOURCE": "app", "GHOSTTY_LOG": "stderr",
    "GHOSTTY_RESOURCES_DIR": inheritedResources,
  ]
}
