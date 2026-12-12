import Foundation

/// The browser's HSTS list, shared by every browser pane and kept in one file.
///
/// A header seen in any pane covers the host in all of them. Each change is saved off the main
/// thread, one at a time in the order it was made, under a lock the file shares with every running
/// instance. A save reads the file again first and applies this build's changes to what the file
/// holds then, so an entry another instance wrote, and another instance's clear, survive it.
///
/// A change whose save failed is carried into the next save only while nobody else has written the
/// file since. A clear whose write failed is finished by the next save under the same condition.
/// See `HSTSFile.Pending`.
///
/// After each save that read the file, the list in memory is what the file holds, with the changes
/// still carried and those still on their way applied on top.
///
/// The file keeps what this build cannot read. See `HSTSFile`. Clear Website Data calls
/// `removeAll`, which removes all of it.
///
/// The one read on the main thread is at launch, bounded by `maxBytes`. A file that must go aside
/// is moved by the queue, so the main thread never waits on the lock.
///
/// A file past the bound is left untouched at launch only when it starts with a newer version.
/// Every build writes `version` as the file's first member, so a newer build's file does. Any
/// other file past the bound is scanned by the queue in fixed windows, which decides it before any
/// save issued after the launch runs.
@MainActor
public final class HSTSStore {
  /// The most bytes a read of the file's entries takes.
  public static let maxBytes = HSTSFile.maxBytes

  private var list: HSTSList
  private let file: HSTSFile?
  private let now: @Sendable () -> Date
  private let queue = DispatchQueue(label: "dev.uniterm.hsts")

  /// The changes handed to the queue that have not landed yet, by the order they were issued.
  private var inFlight: [(id: Int, change: HSTSFile.Change)] = []
  private var lastID = 0

  /// What this build owes the file. The queue reads and writes it. `init` seeds it on the main
  /// actor before the first save is queued, so the two never touch it at once.
  private let pending = PendingBox()

  /// A store with no file, which forgets everything when it goes away.
  public init(now: @escaping @Sendable () -> Date = { Date() }) {
    list = HSTSList()
    file = nil
    self.now = now
  }

  /// A store backed by `file`. The folder is made when the first change is saved.
  public init(file url: URL, now: @escaping @Sendable () -> Date = { Date() }) {
    let file = HSTSFile(url: url, now: now)

    self.file = file
    self.now = now
    list = HSTSList()

    let (reading, state, _) = file.read(whole: false)

    pending.value.seen = state

    switch reading {
    case .readable(let contents):
      list = contents.list
      list.prune(now: now())

    case .setAside, .undecided:
      enqueue(.reread)

    case .missing, .newer, .failed:
      break
    }
  }

  /// The file's name inside the browser's folder.
  public static let fileName = "hsts.json"

  /// The list's file in the browser's folder under Application Support, beside the layout. A debug
  /// build and its tests name another folder, so they never touch the developer's list.
  public static func defaultFile(in directory: URL? = nil) throws -> URL {
    let folder =
      try directory
      ?? FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      )
      .appending(path: "uniterm", directoryHint: .isDirectory)
      .appending(path: "Browser", directoryHint: .isDirectory)

    return folder.appending(path: fileName, directoryHint: .notDirectory)
  }

  public func contains(host: String) -> Bool {
    list.contains(host: host, now: now())
  }

  public func record(host: String, header: String) {
    guard let change = list.change(host: host, header: header, now: now()) else { return }

    list.set(host: change.host, to: change.entry)
    list.prune(now: now())

    enqueue(.set(host: change.host, entry: change.entry))
  }

  /// Records the header of a main-frame response, when the response came over HTTPS. A header on
  /// plain HTTP is ignored, since anyone on the path could have added it. WebKit delivers a
  /// response only after its certificate validated.
  public func noteResponse(from url: URL, header: String?) {
    guard url.scheme?.lowercased() == "https", let header,
      let host = url.host(percentEncoded: false)
    else { return }

    record(host: host, header: header)
  }

  /// Empties the list, and the file of every entry, kept ones included, every kept-aside copy, and
  /// a file from a newer build. It returns once the write is done. False when the file could not be
  /// emptied, so it may still hold hosts. The list in memory is empty either way.
  public func removeAll() async -> Bool {
    await scheduleClear().value
  }

  /// Queues the clear behind every change issued before it, and returns its result to await.
  func scheduleClear() -> Task<Bool, Never> {
    list.removeAll()

    guard file != nil else { return Task { true } }

    let waiter = Waiter()

    enqueue(.clear) { waiter.finish($0) }

    return Task { await waiter.wait() }
  }

  /// Returns once every change issued before it has landed and the list in memory reflects it.
  public func finishSaves() async {
    guard file != nil else { return }

    let waiter = Waiter()

    queue.async {
      DispatchQueue.main.async { MainActor.assumeIsolated { waiter.finish(true) } }
    }

    _ = await waiter.wait()
  }

  /// The hosts this build reads and uses.
  public var count: Int { list.entries.count }

  private func enqueue(
    _ change: HSTSFile.Change, then finished: (@MainActor @Sendable (Bool) -> Void)? = nil
  ) {
    guard let file else { return }

    lastID += 1

    let id = lastID
    let pending = pending

    inFlight.append((id, change))

    queue.async { [weak self] in
      let outcome = file.apply(change, pending: &pending.value)

      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self?.landed(id, outcome)
          finished?(outcome.done)
        }
      }
    }
  }

  /// Takes the list a change left as the list in memory, then applies the changes still on their
  /// way, so the list never loses one this build has issued.
  private func landed(_ id: Int, _ outcome: HSTSFile.Outcome) {
    inFlight.removeAll { $0.id <= id }

    guard var merged = outcome.list else { return }

    for (_, change) in inFlight {
      switch change {
      case .set(let host, let entry): merged.set(host: host, to: entry)
      case .clear: merged.removeAll()
      case .reread: break
      }
    }

    merged.prune(now: now())
    list = merged
  }
}

/// The store's `HSTSFile.Pending`. Its serial queue is the only reader and writer once `init`
/// has seeded it, which is what makes the unchecked conformance sound.
private final class PendingBox: @unchecked Sendable {
  var value = HSTSFile.Pending()
}

/// One result the main actor waits for.
@MainActor
private final class Waiter {
  private var result: Bool?
  private var continuation: CheckedContinuation<Bool, Never>?

  func finish(_ value: Bool) {
    result = value
    continuation?.resume(returning: value)
    continuation = nil
  }

  func wait() async -> Bool {
    if let result { return result }

    return await withCheckedContinuation { continuation = $0 }
  }
}
