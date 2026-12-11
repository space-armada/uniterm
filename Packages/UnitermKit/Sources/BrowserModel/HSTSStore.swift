import Foundation

/// The browser's HSTS list, shared by every browser pane and kept in one file.
///
/// A header seen in any pane covers the host in all of them. Each change is saved off the main
/// thread, one at a time in the order it was made, under a lock the file shares with every running
/// instance. A save reads the file again first and applies only its own change, so an entry
/// another instance wrote, and another instance's clear, survive it. Afterwards the list in memory
/// is what the file holds, with any change still on its way applied on top.
///
/// The file keeps what this build cannot read. See `HSTSFile`. Clear Website Data calls
/// `removeAll`, which removes all of it.
///
/// The one read on the main thread is at launch, bounded by `maxBytes`. A file that must go aside
/// is moved by the queue, so the main thread never waits on the lock.
@MainActor
public final class HSTSStore {
  /// The most bytes a read of the file takes.
  public static let maxBytes = HSTSFile.maxBytes

  private var list: HSTSList
  private let file: HSTSFile?
  private let now: @Sendable () -> Date
  private let queue = DispatchQueue(label: "dev.uniterm.hsts")

  /// The changes handed to the queue that have not landed yet, by the order they were issued.
  private var inFlight: [(id: Int, change: HSTSFile.Change)] = []

  /// The changes whose save did not land, by the order they were issued, at most one per host.
  /// Each later save carries them again until one lands, since a change this build made is one
  /// its next save applies. A clear drops them, as it erases everything issued before it.
  private var unlanded: [(id: Int, host: String, entry: HSTSList.Entry?)] = []

  /// The newest change issued for each host. An older one that failed is not carried, since the
  /// newer one replaces it.
  private var newestForHost: [String: Int] = [:]

  /// The last clear issued. A save issued before it that fails is not carried past it.
  private var lastClear = 0
  private var lastID = 0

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

    switch file.read() {
    case .readable(let contents):
      list = contents.list
      list.prune(now: now())

    case .setAside:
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
    var carried: [(id: Int, host: String, entry: HSTSList.Entry?)] = []

    switch change {
    case .set(let host, let entry):
      newestForHost[host] = id
      unlanded.removeAll { $0.host == host }
      carried = unlanded + [(id, host, entry)]

    case .clear:
      lastClear = id
      unlanded = []
      newestForHost = [:]

    case .reread:
      break
    }

    inFlight.append((id, change))

    let landing = carried
    let changes =
      landing.isEmpty
      ? [change] : landing.map { HSTSFile.Change.set(host: $0.host, entry: $0.entry) }

    queue.async { [weak self] in
      let outcome = file.apply(changes)

      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self?.landed(id, carried: landing, outcome)
          finished?(outcome.done)
        }
      }
    }
  }

  /// Takes what a change left on disk as the list, then applies the changes that have not landed
  /// and those still on their way, so the list in memory never loses one this build has made.
  private func landed(
    _ id: Int, carried: [(id: Int, host: String, entry: HSTSList.Entry?)],
    _ outcome: HSTSFile.Outcome
  ) {
    inFlight.removeAll { $0.id <= id }

    let carriedIDs = Set(carried.map(\.id))

    if outcome.done {
      unlanded.removeAll { carriedIDs.contains($0.id) }
    } else {
      let held = Set(unlanded.map(\.id))

      for change in carried
      where change.id > lastClear && newestForHost[change.host] == change.id
        && !held.contains(change.id)
      {
        unlanded.append(change)
      }

      unlanded.sort { $0.id < $1.id }
    }

    guard var merged = outcome.list else { return }

    let pending =
      (unlanded.map { ($0.id, HSTSFile.Change.set(host: $0.host, entry: $0.entry)) }
      + inFlight.map { ($0.id, $0.change) })
      .sorted { $0.0 < $1.0 }

    for (_, change) in pending {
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
