import AppletFixtures
import AppletKit
import BrowserTestSupport
import ControllerPackage
import ControllerTestSupport
import DirectoryTestSupport
import ExecDriver
import ExecTestSupport
import Foundation
import LookupPool
import LookupTestSupport
import LookupWire
import PaneModel
import ScriptHost
import ScriptTestSupport
import SourceAccess
import Synchronization
import XCTest

@testable import WindowKit

/// A call on a drive that stopped answering, held until the test lets one thing happen.
private final class StuckDrive: Sendable {
  enum Step { case move, finish }

  private struct State {
    var entered = 0
    var moved = 0
    var isOpen = false
    var steps: [Step] = []
  }

  private let state = Mutex(State())
  private let arrived = DispatchSemaphore(value: 0)

  var entered: Int { state.withLock { $0.entered } }
  var moved: Int { state.withLock { $0.moved } }

  /// Holds the calling thread. Each `.move` reports progress once, and `.finish` returns.
  func hold(progress: () throws -> Void = {}) throws {
    let isOpen = state.withLock { state in
      state.entered += 1

      return state.isOpen
    }

    if isOpen { return }

    while true {
      arrived.wait()

      let step = state.withLock { $0.steps.isEmpty ? .finish : $0.steps.removeFirst() }

      if step == .finish { return }

      try progress()
      state.withLock { $0.moved += 1 }
    }
  }

  func move() {
    state.withLock { $0.steps.append(.move) }
    arrived.signal()
  }

  /// Lets one held call return.
  func finish() {
    state.withLock { $0.steps.append(.finish) }
    arrived.signal()
  }

  /// Lets every held call return, and every later one pass.
  func open() {
    let held = state.withLock { state in
      state.isOpen = true

      return state.entered
    }

    for _ in 0..<held { arrived.signal() }
  }
}

/// The share that the lookups say holds the package.
private let share = MountedVolume(
  mountPoint: Data("/Volumes/Share".utf8), source: Data("server:/share".utf8),
  fileSystemType: "nfs", identifier: 7 << 32, isLocal: false)

/// What a pane's Run does when the drive of its driver package, of its interpreter, or of a folder
/// it looks up does not answer. The drive is a blocking read in place of the package's own, or a
/// folder lookup that is held, and the limits run on a clock that the test moves. No real drive is
/// involved, so these cannot prove how a given file system fails.
@MainActor
final class ExecDriverDriveTests: XCTestCase {
  private var runs: URL!
  private var fixture: ExecPaneFixture!
  private let drive = StuckDrive()

  /// What holds the reads that others make of the package's drive, and those reads.
  private let others = StuckDrive()
  private var otherReads: [Task<Void, any Error>] = []
  private let clock = ManualClock()
  private let folders = HeldFolders()
  private var startFolder = ""

  private static let onShare = DriverPath.found(FileIdentity(device: 7, inode: 1))

  private let reads = DriveReads(volumes: { [share] })

  override func setUp() async throws {
    runs = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("uniterm-driverdrive-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)

    fixture = try ExecPaneFixture()
    fixture.windows.driverRunsRoot = runs

    let work = fixture.scratch.appendingPathComponent("work")

    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    startFolder = try XCTUnwrap(RealPath.of(work.path).value)
  }

  override func tearDown() async throws {
    drive.open()
    others.open()
    folders.answer(startFolder)

    for read in otherReads { _ = await read.result }

    fixture.cleanUp()
    try? FileManager.default.removeItem(at: runs)

    fixture = nil
  }

  private func openWindow(
    look: @escaping DriverPathLooking = { _ in ExecDriverDriveTests.onShare }
  ) throws -> (MainWindowController, NodeID) {
    let controller = try fixture.openWindow()

    controller.driverChecks.look = look
    controller.driverChecks.reads = reads
    controller.driverChecks.clock = clock

    return (controller, controller.focusedPane)
  }

  private func stickReads(of controller: MainWindowController) {
    let drive = drive

    controller.driverChecks.readPackage = { path, progress in
      try drive.hold(progress: progress)

      return try DriverPackageVerifier.read(at: path, progress: progress)
    }
  }

  /// A viewer's read of the package's drive, which asks between its chunks, as a viewer's does.
  private func readAsAViewer(first: Bool = false) {
    let reads = reads
    let others = others

    otherReads.append(
      Task {
        try await reads.run(
          onDriveOf: FileIdentity(device: 7, inode: 2), as: .view, isSelected: { first }
        ) { turn in
          try others.hold { if turn.isCancelled { throw CancellationError() } }
        }
      })
  }

  private func holdEveryPlace() async {
    for _ in 0..<DriveReads.placesPerDrive { readAsAViewer() }

    await waitUntil("every place is held") { others.entered == DriveReads.placesPerDrive }
  }

  /// Presses Run, and returns once it waits for a place with its limit timed.
  private func runIntoTheLine(
    _ controller: MainWindowController, _ pane: NodeID, behind: Int = 0
  ) async {
    controller.runExecDriver(pane)
    await waitUntil("Run waits for a place") {
      reads.waiting == behind + 1 && clock.sleeping == 2
    }
  }

  private func declare(
    _ package: URL, to controller: MainWindowController, _ pane: NodeID, in directory: String? = nil
  ) throws {
    try controller.declareExecDriver(
      try ExecDeclaration(
        package: package.path,
        arguments: ExecTestDriver.arguments("env", type: SlidesFixture.typeID, []),
        directory: directory, environmentKeys: []),
      for: pane)
  }

  private func holdFolderLookups() {
    fixture.windows.folderResolver = folders.resolving
    fixture.windows.linkResolver = folders.resolving
    reads.askLookups { _ in .named("Share") }
  }

  /// Returns once the lookup of `folder` is held with its limit and its words timed.
  private func lookupHeld(_ folder: String) async {
    await waitUntil("the lookup of \(folder) is held and timed") {
      folders.waiting.contains(folder) && clock.sleeping == 2
    }
  }

  private var requests: [ExecLaunchAuthority.Request] {
    fixture.windows.launchAuthority.requests
  }

  private func assertEndedForItsStartFolder(
    _ controller: MainWindowController, _ pane: NodeID, file: StaticString = #filePath,
    line: UInt = #line
  ) async throws {
    let reason = try await pass(.seconds(5), untilEnded: controller, pane)

    XCTAssertTrue(
      reason.contains("The folder \(startFolder) could not be checked"), reason, file: file,
      line: line)
    XCTAssertTrue(
      reason.contains("The drive \u{201C}Share\u{201D} did not answer within 5 seconds."), reason,
      file: file, line: line)
    XCTAssertTrue(
      reason.hasSuffix("Choose Restart to try again."), reason, file: file, line: line)
    XCTAssertEqual(
      controller.execStatus(of: pane)?.action, "Restart", file: file, line: line)
    XCTAssertEqual(controller.execAttachments[pane]?.run, 0, file: file, line: line)
    XCTAssertEqual(runFolders(), [], file: file, line: line)
  }

  /// Catches a package's Run that waits without end on the folder it starts in.
  func testAStartFolderThatNeverAnswersEndsAPackagesRun() async throws {
    let (controller, pane) = try openWindow()

    holdFolderLookups()
    folders.hold(startFolder)
    try declare(try fixture.makePackage(), to: controller, pane, in: startFolder)
    controller.runExecDriver(pane)
    await waitUntil("the folder is looked up") { folders.waiting.contains(startFolder) }

    try await assertEndedForItsStartFolder(controller, pane)
    XCTAssertTrue(requests.isEmpty)
  }

  /// Catches a bare executable's Run that waits without end on the folder it starts in.
  func testAStartFolderThatNeverAnswersEndsABareDriversRun() async throws {
    let (controller, pane) = try openWindow()

    holdFolderLookups()
    folders.hold(startFolder)
    try controller.declareExecDriver(
      fixture.declaration("exit", ["0"], directory: startFolder), for: pane)
    controller.runExecDriver(pane)
    await waitUntil("the folder is looked up") { folders.waiting.contains(startFolder) }

    try await assertEndedForItsStartFolder(controller, pane)
    XCTAssertTrue(requests.isEmpty)
  }

  /// Catches a start, after the user allowed it, that waits without end on the folder.
  func testAStartFolderThatFallsSilentBeforeTheStartEndsRun() async throws {
    for isPackage in [true, false] {
      let (controller, pane) = try openWindow()

      holdFolderLookups()
      folders.hold(startFolder, after: 1)

      if isPackage {
        try declare(try fixture.makePackage(), to: controller, pane, in: startFolder)
      } else {
        try controller.declareExecDriver(
          fixture.declaration("exit", ["0"], directory: startFolder), for: pane)
      }

      controller.runExecDriver(pane)
      await waitUntil("the launch reaches the panel") { !requests.isEmpty }
      fixture.windows.launchAuthority.decide(try XCTUnwrap(requests.first?.id), .allowOnce)
      await waitUntil("the start looks its folder up") { folders.waiting.contains(startFolder) }

      try await assertEndedForItsStartFolder(controller, pane)

      folders.answer(startFolder)
      controller.execPaneClosed(pane)
    }
  }

  /// Catches a limit that cuts off a folder that answers late and inside it, and a Restart that
  /// counts the silence from before it was pressed.
  func testRestartWaitsForTheStartFolderAfresh() async throws {
    let (controller, pane) = try openWindow()

    holdFolderLookups()
    folders.hold(startFolder)
    try declare(try fixture.makePackage(), to: controller, pane, in: startFolder)
    controller.runExecDriver(pane)
    await waitUntil("the folder is looked up") { folders.waiting.contains(startFolder) }
    try await assertEndedForItsStartFolder(controller, pane)

    controller.runExecDriver(pane)
    await lookupHeld(startFolder)
    clock.advance(by: .seconds(4))
    try await Task.sleep(for: .milliseconds(100))

    XCTAssertNil(ended(controller, pane), "Restart did not start the wait afresh")

    folders.answer(startFolder)
    await waitUntil("the late answer reaches the panel") { !requests.isEmpty }
  }

  /// Catches a strip that says nothing of the drive while the folder is looked up.
  func testTheStripNamesTheDriveOfTheStartFolderAfterHalfASecond() async throws {
    let (controller, pane) = try openWindow()

    holdFolderLookups()
    folders.hold(startFolder)
    try declare(try fixture.makePackage(), to: controller, pane, in: startFolder)
    controller.runExecDriver(pane)
    await lookupHeld(startFolder)

    XCTAssertEqual(controller.execStatus(of: pane)?.text.contains("Waiting for"), false)

    clock.advance(by: .milliseconds(500))

    await waitUntil("the strip names the drive") {
      controller.execStatus(of: pane)?.text.hasSuffix(
        "is being verified. Waiting for \u{201C}Share\u{201D}.") == true
    }
  }

  /// Catches a launch that never asks because a folder its package lists does not answer.
  func testAListedFolderThatNeverAnswersIsNamedInThePrompt() async throws {
    let (controller, pane) = try openWindow()
    let listed = startFolder

    holdFolderLookups()
    folders.hold(listed)
    try declare(
      try fixture.makePackage(
        permissions: [#"{"kind": "path-read", "directories": ["\#(listed)"]}"#]),
      to: controller, pane)
    controller.runExecDriver(pane)
    await lookupHeld(listed)
    clock.advance(by: .milliseconds(500))

    await waitUntil("the strip names the drive") {
      controller.execStatus(of: pane)?.text.hasSuffix(
        "Waiting for \u{201C}Share\u{201D}.") == true
    }

    clock.advance(by: .seconds(5))
    await waitUntil("the launch reaches the panel") { !requests.isEmpty }

    let notice = try XCTUnwrap(requests.first?.review?.trustNotice)

    XCTAssertTrue(
      notice.contains("The drive \u{201C}Share\u{201D} did not answer within 5 seconds."), notice)
    XCTAssertEqual(controller.execStatus(of: pane)?.text.contains("Waiting for"), false)
  }

  /// Catches a Run that sits out the pause between a drive's helper restarts, which could use up
  /// its whole limit. The pool's own clock never moves here.
  func testRunWaitsOutNoPauseBetweenHelperRestarts() async throws {
    let helper = FakeLookups(list: { _, _, _ in 0 })
    let pool = LookupPool.fake(helper, schedule: FakeClock().schedule)
    let path = try XCTUnwrap(LookupPath(startFolder))

    for _ in 0..<2 {
      _ = await pool.answer(.open(path), for: .noPane)
      helper.crash()
    }

    fixture.windows.folderResolver = LookupFolderResolver.resolving(over: pool)
    fixture.windows.linkResolver = LookupFolderResolver.tracing(over: pool)

    let (controller, pane) = try openWindow()

    try controller.declareExecDriver(
      fixture.declaration("exit", ["0"], directory: startFolder), for: pane)
    controller.runExecDriver(pane)

    await waitUntil("the launch reaches the panel") { !requests.isEmpty }
  }

  private func waitUntil(
    _ what: String, file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool
  ) async {
    let deadline = Date().addingTimeInterval(10)

    while !condition() {
      guard Date() < deadline else {
        return XCTFail("timed out waiting until \(what)", file: file, line: line)
      }

      try? await Task.sleep(for: .milliseconds(5))
    }
  }

  private func ended(_ controller: MainWindowController, _ pane: NodeID) -> String? {
    if case .ended(let text)? = controller.execAttachments[pane]?.state { return text }

    return nil
  }

  /// Moves the clock on, a limit at a time, until the Run ends.
  private func pass(
    _ limit: Duration, untilEnded controller: MainWindowController, _ pane: NodeID
  ) async throws -> String {
    for _ in 0..<100 where ended(controller, pane) == nil {
      if clock.sleeping > 0 { clock.advance(by: limit) }

      try await Task.sleep(for: .milliseconds(10))
    }

    return try XCTUnwrap(ended(controller, pane), "Run never ended")
  }

  private func runFolders() -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: runs.path)) ?? []
  }

  /// Catches a Run that waits without end on a lookup, and a reason that names no drive.
  func testALookupThatNeverAnswersEndsRunWithTheDrivesName() async throws {
    let (controller, pane) = try openWindow(look: { _ in
      try? await Task.sleep(for: .seconds(3600))

      return .absent
    })

    reads.askLookups { _ in .named("Share") }
    try declare(try fixture.makePackage(), to: controller, pane)
    controller.runExecDriver(pane)

    let reason = try await pass(.seconds(5), untilEnded: controller, pane)

    XCTAssertTrue(reason.contains("The drive \u{201C}Share\u{201D} did not answer"), reason)
    XCTAssertEqual(controller.execStatus(of: pane)?.action, "Restart")
    XCTAssertEqual(runFolders(), [])
  }

  /// Catches a read with no end, a reason that names no drive, a stuck read that gives its place
  /// back before it returns, a late copy that stays, and a Restart that does not read again.
  func testAStuckReadEndsRunAndKeepsItsPlaceUntilItReturns() async throws {
    let (controller, pane) = try openWindow()

    stickReads(of: controller)
    try declare(try fixture.makePackage(), to: controller, pane)
    controller.runExecDriver(pane)
    await waitUntil("the read starts") { drive.entered == 1 }

    let reason = try await pass(.seconds(8), untilEnded: controller, pane)

    XCTAssertTrue(reason.contains("The drive \u{201C}Share\u{201D} stopped answering"), reason)
    XCTAssertEqual(controller.execStatus(of: pane)?.action, "Restart")
    XCTAssertEqual(reads.held, 1, "a stuck read gave its place back")

    drive.open()
    await waitUntil("the stuck read returns") { reads.held == 0 }
    XCTAssertEqual(runFolders(), [])

    controller.runExecDriver(pane)
    await waitUntil("Restart reaches the panel") {
      !fixture.windows.launchAuthority.requests.isEmpty
    }
  }

  /// Catches a Run that waits without end for a place, on a drive whose lookup still answers, and a
  /// Restart that counts the silence from before it was pressed.
  func testAWaitForAPlaceOnASilentDriveEndsRun() async throws {
    let (controller, pane) = try openWindow()

    await holdEveryPlace()
    try declare(try fixture.makePackage(), to: controller, pane)
    await runIntoTheLine(controller, pane)

    let reason = try await pass(.seconds(8), untilEnded: controller, pane)

    XCTAssertTrue(reason.contains("The drive \u{201C}Share\u{201D} stopped answering"), reason)
    XCTAssertEqual(controller.execStatus(of: pane)?.action, "Restart")
    XCTAssertEqual(reads.waiting, 0, "the Run that ended is still in line")
    XCTAssertEqual(reads.held, DriveReads.placesPerDrive)

    await runIntoTheLine(controller, pane)
    clock.advance(by: .seconds(7))
    try await Task.sleep(for: .milliseconds(100))

    XCTAssertNil(ended(controller, pane), "Restart did not start the wait afresh")

    others.open()
    await waitUntil("Restart reaches the panel") {
      !fixture.windows.launchAuthority.requests.isEmpty
    }
  }

  /// Catches a wait for a place that is cut off behind reads that still move, whether they answer
  /// with a chunk or by returning.
  func testAWaitBehindReadsThatStillAnswerIsNotEnded() async throws {
    let (controller, pane) = try openWindow()

    await holdEveryPlace()
    readAsAViewer(first: true)
    await waitUntil("a viewer is first in line") { reads.waiting == 1 }
    try declare(try fixture.makePackage(), to: controller, pane)
    await runIntoTheLine(controller, pane, behind: 1)

    for step in 1...4 {
      clock.advance(by: .seconds(4))
      others.move()
      await waitUntil("a read moves") { others.moved == step }
      clock.advance(by: .seconds(3))
      await waitUntil("the limit is timed again") { clock.sleeping > 0 }
      try await Task.sleep(for: .milliseconds(50))

      XCTAssertNil(ended(controller, pane), "ended after \(step * 7) seconds behind moving reads")
    }

    clock.advance(by: .seconds(4))
    others.finish()
    await waitUntil("the viewer behind takes the place") { others.entered == 5 }
    clock.advance(by: .seconds(7))
    await waitUntil("the limit is timed again") { clock.sleeping > 0 }
    try await Task.sleep(for: .milliseconds(50))

    XCTAssertNil(ended(controller, pane), "a read that returned did not count as an answer")

    others.open()
    await waitUntil("the launch reaches the panel") {
      !fixture.windows.launchAuthority.requests.isEmpty
    }
  }

  /// Catches a Run ended for a silent drive while the places are held by reads that are done with
  /// the drive and wait for something else.
  func testAWaitBehindReadsThatAreDoneWithTheDriveIsNotEnded() async throws {
    let (controller, pane) = try openWindow()
    let reads = reads
    let decoding = Mutex(true)
    let parked = Mutex(0)

    for _ in 0..<DriveReads.placesPerDrive {
      let descriptor = Darwin.open("/dev/null", O_RDONLY)
      let source = SourceFile(
        URL(fileURLWithPath: "/dev/null"),
        checked: CheckedFile(
          file: LookupFile(descriptor: descriptor, device: 7),
          identity: FileIdentity(device: 7, inode: 2)))

      otherReads.append(
        Task {
          try await reads.read(source, as: .view) { _, _ in
          } then: { _ in
            parked.withLock { $0 += 1 }

            while decoding.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
          }
        })
    }

    defer { decoding.withLock { $0 = false } }

    await waitUntil("every place is parked") {
      parked.withLock { $0 } == DriveReads.placesPerDrive
    }
    try declare(try fixture.makePackage(), to: controller, pane)
    await runIntoTheLine(controller, pane)

    for step in 1...3 {
      clock.advance(by: .seconds(8))
      await waitUntil("the limit is timed again") { clock.sleeping > 0 }
      try await Task.sleep(for: .milliseconds(50))

      XCTAssertNil(ended(controller, pane), "ended after \(step * 8) seconds with no read")
    }

    decoding.withLock { $0 = false }
    await waitUntil("the launch reaches the panel") {
      !fixture.windows.launchAuthority.requests.isEmpty
    }
  }

  /// Catches a limit on the whole read, which would cut off a slow drive that still answers.
  func testAReadThatStillMovesIsNotEnded() async throws {
    let (controller, pane) = try openWindow()

    stickReads(of: controller)
    try declare(try fixture.makePackage(), to: controller, pane)
    controller.runExecDriver(pane)
    await waitUntil("the read starts") { drive.entered == 1 && clock.sleeping > 0 }

    for step in 1...6 {
      clock.advance(by: .seconds(4))
      drive.move()
      await waitUntil("the read moves") { drive.moved == step }
      clock.advance(by: .seconds(3))
      await waitUntil("the limit is timed again") { clock.sleeping > 0 }

      XCTAssertNil(ended(controller, pane), "ended after \(step * 7) seconds of a moving read")
    }

    drive.open()
    await waitUntil("the launch reaches the panel") {
      !fixture.windows.launchAuthority.requests.isEmpty
    }
  }

  /// Catches a read on one of Swift's shared threads. One read for each core, each on a drive of its
  /// own, would then leave none for other work.
  func testStuckReadsHoldNoSharedThread() async throws {
    let devices = Mutex<UInt64>(100)
    let (controller, pane) = try openWindow(look: { _ in
      let device = devices.withLock { device in
        device += 1

        return device
      }

      return .found(FileIdentity(device: device, inode: 1))
    })

    stickReads(of: controller)

    let package = try fixture.makePackage()
    let count = ProcessInfo.processInfo.activeProcessorCount + 1

    for number in 1...count {
      try declare(package, to: controller, pane)
      controller.runExecDriver(pane)

      await waitUntil("read \(number) starts") { drive.entered == number }

      guard drive.entered == number else { break }
    }

    let ran = expectation(description: "other work of default priority ran")

    Task.detached { ran.fulfill() }

    await fulfillment(of: [ran], timeout: 3)
  }

  /// Catches a copy that stays when the pane that asked for it is gone.
  func testClosingThePaneDuringTheReadLeavesNoCopy() async throws {
    let (controller, pane) = try openWindow()

    stickReads(of: controller)
    try declare(try fixture.makePackage(), to: controller, pane)
    controller.runExecDriver(pane)
    await waitUntil("the read starts") { drive.entered == 1 }

    controller.execPaneClosed(pane)
    drive.open()
    await waitUntil("the read returns") { reads.held == 0 }

    XCTAssertEqual(runFolders(), [])
  }

  /// Catches a strip that says nothing of the drive it waits on.
  func testTheStripNamesTheDriveAfterHalfASecond() async throws {
    let (controller, pane) = try openWindow()

    stickReads(of: controller)
    try declare(try fixture.makePackage(), to: controller, pane)
    controller.runExecDriver(pane)
    await waitUntil("the read starts") { drive.entered == 1 && clock.sleeping == 2 }

    XCTAssertEqual(controller.execStatus(of: pane)?.text.contains("Waiting for"), false)

    clock.advance(by: .milliseconds(500))

    await waitUntil("the strip names the drive") {
      controller.execStatus(of: pane)?.text.hasSuffix(
        "is being verified. Waiting for \u{201C}Share\u{201D}.") == true
    }
  }

  /// Catches an interpreter check with no end, and one that keeps its copy when it ends the Run.
  func testAStuckInterpreterCheckEndsRunWithTheDrivesName() async throws {
    let (controller, pane) = try openWindow()
    let drive = drive

    controller.driverChecks.canRun = { _ in
      try? drive.hold()

      return true
    }

    var builder = ControllerPackageBuilder(files: ["driver.pl": Data("1;\n".utf8)])

    builder.entryKind = "interpreter"
    builder.entry = "driver.pl"
    builder.entryFields = #", "command": "perl""#
    builder.permissions = []
    builder.extraFields = [#""role": "driver""#]

    try declare(
      try builder.write(to: fixture.scratch.appendingPathComponent("script")), to: controller, pane)
    controller.runExecDriver(pane)

    let authority = fixture.windows.launchAuthority

    await waitUntil("the launch reaches the panel") { !authority.requests.isEmpty }
    authority.decide(
      try XCTUnwrap(authority.requests.first?.id), .allowOnce, interpreter: "/usr/bin/perl")
    await waitUntil("the check starts") { drive.entered == 1 }

    let reason = try await pass(.seconds(8), untilEnded: controller, pane)

    XCTAssertTrue(reason.contains("The drive \u{201C}Share\u{201D} stopped answering"), reason)
    XCTAssertEqual(runFolders(), [])
  }

  /// Catches a check that opens the interpreter. One that may be run and not read works.
  func testAnInterpreterThatMayBeRunAndNotReadPasses() throws {
    let interpreter = fixture.scratch.appendingPathComponent("interpreter")

    try Data("synthetic".utf8).write(to: interpreter)
    XCTAssertEqual(chmod(interpreter.path, 0o111), 0)

    XCTAssertTrue(ExecPackageRun.canRun(interpreter.path))
  }
}

/// The lookup of a driver's package or interpreter, through a real pool in front of a fake helper.
final class HelperDriverPathLookerTests: XCTestCase {
  /// Catches a path that could not be checked read as one that is not there, and a lookup that
  /// opens the file, which would refuse an interpreter that may be run and not read.
  func testEachAnswerOfTheHelperIsReadAsItIs() async {
    let helper = FakeLookups(
      list: { _, _, _ in 0 },
      info: { path, _ in
        switch path {
        case "/folder": .success(FakeLookups.folder(path))
        case "/gone": .failure(.posix(ENOENT))
        default: .failure(.posix(EIO))
        }
      })
    let look = HelperDriverPathLooker.looking(over: .fake(helper))

    guard case .found = await look("/folder") else { return XCTFail("a folder was not found") }

    let gone = await look("/gone")
    XCTAssertEqual(gone, .absent)

    let broken = await look("/broken")
    XCTAssertEqual(broken, .unchecked(LookupUnchecked.failed(EIO).message))
  }
}
