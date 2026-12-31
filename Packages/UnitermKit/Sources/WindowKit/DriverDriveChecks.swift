import ScriptHost
import SourceAccess
import Synchronization

/// What a lookup of a driver's package or interpreter says, with the links on its path followed.
public enum DriverPath: Sendable, Equatable {
  /// Something is there, on the drive that holds this file.
  case found(FileIdentity)

  case absent

  /// The path could not be checked, with why.
  case unchecked(String)
}

/// Looks a path up without opening it. It must answer at once when its task is cancelled.
public typealias DriverPathLooking = @Sendable (String) async -> DriverPath

/// How long a driver's launch waits on the drive of its package or interpreter. A user pressed Run
/// and waits, so each limit is a few seconds. Nothing is tried again by itself. Run and Restart each
/// start both waits afresh, at once.
enum DriverDriveLimits {
  /// The whole lookup. A drive that answers does so well within this, and one that has to spin up or
  /// reconnect first is often back by the time the user chooses Restart.
  static let lookup = Duration.seconds(5)

  /// The longest a read may go with no answer from the drive. The count starts again with each
  /// answer, so a slow read that still moves is never cut off, however long it takes in all. It is
  /// longer than the lookup's limit, since a lookup can be answered from a cache, which leaves the
  /// read to be the first call that wakes the drive.
  static let stall = Duration.seconds(8)

  /// How long a wait goes on before the pane names the drive.
  static let words = Duration.milliseconds(500)
}

/// The drive did not answer within a limit. `drive` is its name in quotes, where one is known.
struct DriveSilent: Error {
  enum Wait { case lookup, read }

  let wait: Wait
  let drive: String?

  var reason: String {
    let name = drive.map { "The drive \($0)" } ?? "Its drive"

    switch wait {
    case .lookup:
      return "\(name) did not answer within \(DriverDriveLimits.lookup.components.seconds) seconds."

    case .read:
      return "\(name) stopped answering, and nothing more came from it for "
        + "\(DriverDriveLimits.stall.components.seconds) seconds."
    }
  }
}

/// What the drive's part of a launch came to.
enum DriveRead<Value: Sendable>: Sendable {
  case read(Value)
  case absent
  case unchecked(String)
}

/// The reads that a driver's launch makes of files the user keeps anywhere, such as on a network
/// drive.
struct DriverDriveChecks {
  var look: DriverPathLooking = WindowSet.noDriverPathLooker

  var reads = DriveReads.shared

  /// Times the limits. It stands still while the Mac sleeps, so a launch is not ended for that.
  var clock: any Clock<Duration> = SuspendingClock()

  var readPackage:
    @Sendable (_ path: String, _ progress: () throws -> Void) throws -> DriverPackageContents = {
      try DriverPackageVerifier.read(at: $0, progress: $1)
    }

  var canRun: @Sendable (String) -> Bool = { ExecPackageRun.canRun($0) }

  /// Looks `path` up, then runs `read` in a turn of the drive that holds it, so a drive that stopped
  /// answering holds no thread that other work needs. `say` gets the drive's name once the wait has
  /// lasted, and nil when it is over.
  ///
  /// `read` calls its argument each time the drive answers, which also ends a read that nobody waits
  /// for any more. A read that goes silent throws `DriveSilent` at once, and keeps its place on the
  /// drive until it returns. The wait for a place has no limit, as no viewer's wait has one.
  @MainActor
  func onDrive<Value: Sendable>(
    of path: String, saying say: @escaping @MainActor (String?) -> Void,
    _ read: @escaping @Sendable (_ answered: () throws -> Void) throws -> Value
  ) async throws -> DriveRead<Value> {
    let words = DriveWords(path: path, reads: reads, clock: clock, say: say)

    defer { words.end() }

    let look = look
    let drives = reads
    let found = try await Self.within(
      DriverDriveLimits.lookup, on: clock, of: .lookup, timedFromNow: true,
      drive: { drives.driveName(of: path) }
    ) { _ in await look(path) }

    try Task.checkCancellation()

    let identity: FileIdentity

    switch found {
    case .found(let found): identity = found
    case .absent: return .absent
    case .unchecked(let reason): return .unchecked(reason)
    }

    words.found(on: identity.device)

    let value = try await Self.within(
      DriverDriveLimits.stall, on: clock, of: .read, timedFromNow: false,
      drive: { drives.driveName(of: path, heldOn: identity.device) }
    ) { answered in
      try await drives.run(onDriveOf: identity, as: .view) { turn in
        let moved = {
          if turn.isCancelled { throw CancellationError() }

          answered()
        }

        try moved()

        return try read(moved)
      }
    }

    return .read(value)
  }

  /// Runs `operation`, and throws `DriveSilent` once `limit` passes with no call of its argument.
  /// The count starts now, or at the first call when `timedFromNow` is false, so a wait for a place
  /// is not counted.
  private static func within<C: Clock, Value: Sendable>(
    _ limit: Duration, on clock: C, of wait: DriveSilent.Wait, timedFromNow: Bool,
    drive: @escaping @Sendable () -> String?,
    _ operation:
      @escaping @Sendable (_ answered: @escaping @Sendable () -> Void) async throws -> Value
  ) async throws -> Value where C.Duration == Duration {
    let last = LastAnswer<C.Instant>(timedFromNow ? clock.now : nil)

    return try await withThrowingTaskGroup(of: Value.self) { group in
      group.addTask {
        try await operation { last.note(clock.now) }
      }

      group.addTask {
        while true {
          let deadline = (last.instant ?? clock.now).advanced(by: limit)

          try await clock.sleep(until: deadline, tolerance: nil)

          if let answered = last.instant, clock.now >= answered.advanced(by: limit) {
            // Named before the wait is withdrawn, while the lookups still know which drive it
            // reached.
            throw DriveSilent(wait: wait, drive: drive())
          }
        }
      }

      defer { group.cancelAll() }

      guard let value = try await group.next() else { throw CancellationError() }

      return value
    }
  }
}

/// When a drive last answered one wait.
private final class LastAnswer<Instant: Sendable>: Sendable {
  private let value: Mutex<Instant?>

  init(_ instant: Instant?) {
    value = Mutex(instant)
  }

  var instant: Instant? { value.withLock { $0 } }

  func note(_ instant: Instant) {
    value.withLock { $0 = instant }
  }
}

/// Names the drive of one launch's wait, once it has lasted.
@MainActor
private final class DriveWords {
  private let path: String
  private let reads: DriveReads
  private let say: @MainActor (String?) -> Void
  private var device: UInt64?
  private var isDue = false
  private var timer: Task<Void, Never>?

  init(
    path: String, reads: DriveReads, clock: any Clock<Duration>,
    say: @escaping @MainActor (String?) -> Void
  ) {
    self.path = path
    self.reads = reads
    self.say = say

    timer = Task { [weak self] in
      do { try await clock.sleep(for: DriverDriveLimits.words) } catch { return }

      self?.isDue = true
      self?.tell()
    }
  }

  /// The lookup says which drive holds the file, which its path alone may not.
  func found(on device: UInt64) {
    self.device = device

    if isDue { tell() }
  }

  func end() {
    timer?.cancel()
    say(nil)
  }

  private func tell() {
    guard timer?.isCancelled == false else { return }

    say(reads.driveName(of: path, heldOn: device))
  }
}
