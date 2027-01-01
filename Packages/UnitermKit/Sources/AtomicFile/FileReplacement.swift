import Foundation

/// Writes a file a person chose, so a crash or a failed write does not lose it. The new file is
/// flushed and measured before it takes the old one's place.
///
/// This differs from `AtomicFile.write`, which makes a private file for the app's own state. A
/// person's file keeps its permissions and other metadata when it is replaced, as `carryMetadata`
/// says, and a new file gets the default permissions. The temporary file has a name of its own for every call, so two writes
/// to one path never share one. The name holds no part of the target's, so a target name at the file
/// system's limit still saves.
///
/// Every write says what it may take the place of, as an `Expected`, and replaces nothing else.
/// That is compared once the new file is complete. Writes of this process to one file take turns
/// from the comparison through the replacement, so only one of two that expected the same file
/// replaces it.
///
/// Another program takes no turn, and no system call compares a file and replaces it in one step.
/// So its change can be lost from the moment the comparison starts to read the target. A last look
/// at the target's `Stamp` just before the replacement catches a change made since that moment,
/// except one the stamp cannot show, and nothing covers what lands after that look.
///
/// The new file takes the old one's place by one rename, so the name holds a whole file at every
/// moment on a local drive. A rename asks no leave of the file it replaces, so the write first
/// checks that the user may write it.
///
/// A failed save on a local drive leaves the old file as it was. On an SMB share macOS replaces a
/// file in two or three steps, so another program can be told for a moment that the file does not
/// exist, which nothing here can close. The old file can also be deleted before the rename fails.
/// So a failed rename removes the new file only once the old one is seen to be at the name still.
/// Otherwise the new file takes the name if it is free, or stays where it was staged, and the
/// failure is `NotFinished`, which names it. A failed save so never loses both versions. A crash or
/// a power cut between the share's steps is not covered.
///
/// No write takes a folder's place, whatever it expected, since that would delete all the folder
/// holds. One that another program puts at the name after the last look is refused by the rename.
///
/// A name that is a link is written through, as `Link` says, only by a write whose expectation
/// recorded that link. A link that appears after the caller's look is not followed.
public enum FileReplacement {
  /// A write whose caller's check said it may not replace the file. The old file stays as it was.
  public struct Declined: Error, LocalizedError, Sendable {
    public var errorDescription: String? { "The file was not replaced." }
  }

  /// A write that found a folder at its target, and left it as it was. Asking again about the same
  /// name cannot help, so it is not a `TargetChanged`.
  public struct FolderThere: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? {
      "A folder with that name is there, so nothing was replaced. Choose another name."
    }
  }

  /// A write that found a pipe, a socket, or a device at a target its caller had not read, and left
  /// it as it was. Asking again about the same name cannot help, so it is not a `TargetChanged`.
  public struct NotAFile: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? {
      "Something that is not a file is there, so nothing was replaced. Choose another name."
    }
  }

  /// A write over a file the user may not write, which is left as it was. Asking again about the
  /// same name cannot help, so it is not a `TargetChanged`.
  public struct NotWritable: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? {
      "You may not write this file, so nothing was replaced. Choose another name."
    }
  }

  /// A save whose rename failed when the old file could no longer be seen at the name, and whose
  /// new file could not take the name either. The new file is not removed, since it may be the only
  /// copy left.
  public struct NotFinished: Error, LocalizedError, Equatable, Sendable {
    /// Where the new file is.
    public var kept: URL

    /// What the system said of the rename.
    public var reason: String

    public var errorDescription: String? {
      "The new contents are kept in the hidden file \u{201C}\(kept.path)\u{201D}. The save did not "
        + "finish: \(reason)."
    }
  }

  /// A write that found something other than what it expected at its target, and left it as it was.
  public struct TargetChanged: Error, LocalizedError, Equatable, Sendable {
    /// True when the write expected nothing at the name.
    public var appeared: Bool

    public var errorDescription: String? {
      appeared
        ? "A file appeared there, so nothing was replaced."
        : "The file there changed after you chose it, so nothing was replaced."
    }
  }

  /// What a write may take the place of. There is no case for whatever happens to be there.
  public indirect enum Expected: Sendable, Equatable {
    /// Nothing was at the name. A file there by the time of the write is left as it is.
    case nothing

    /// The file that holds exactly these bytes, which the caller read. A file that is gone, holds
    /// other bytes, or cannot be read is left as it is, and the write fails.
    case bytes(Data)

    /// The file a person agreed to replace without the caller reading it, as it was seen. A file
    /// that is gone leaves nothing to protect, so the write takes the free name.
    case file(Stamp)

    /// A file the caller tried to read and could not. One that is gone, readable by now, or no
    /// longer as it was seen is left as it is, and the write fails.
    case unreadable(Stamp)

    /// A link, and where it led, as they were seen. The write goes to the file it leads to, or
    /// creates that file when there was none. A link or a file that is no longer as it was seen is
    /// left as it is, and the write fails.
    case link(Link)

    /// A link as it was seen, and what may be replaced where it leads, for a caller that found that
    /// out for itself, as by reading the file. The write goes there. A link that is no longer as it
    /// was seen fails the write, as does a file there that the second value would refuse.
    case through(Link, Expected)
  }

  /// A file as it is seen without reading it: its identity, size, permissions, and times.
  ///
  /// Two different contents can leave one stamp. A write of the same size within one step of the
  /// volume's clock does, and so does one by a program that puts the modification time back, on a
  /// volume with no change time of its own. A change to metadata alone changes the stamp.
  public struct Stamp: Sendable, Equatable {
    private var device: Int64
    private var inode: UInt64
    private var mode: UInt32
    private var size: Int64
    private var modified: [Int]
    private var changed: [Int]

    /// The stamp of the entry at `url`, a link as itself, or nil when there is none to see.
    fileprivate init?(at url: URL) {
      var status = stat()

      guard url.withUnsafeFileSystemRepresentation({ $0.map { lstat($0, &status) } ?? -1 }) == 0
      else { return nil }

      self.init(status)
    }

    init(_ status: stat) {
      device = Int64(status.st_dev)
      inode = UInt64(status.st_ino)
      mode = UInt32(status.st_mode)
      size = Int64(status.st_size)
      modified = [status.st_mtimespec.tv_sec, status.st_mtimespec.tv_nsec]
      changed = [status.st_ctimespec.tv_sec, status.st_ctimespec.tv_nsec]
    }

    fileprivate func isSameEntry(as other: Stamp) -> Bool {
      device == other.device && inode == other.inode
    }

    fileprivate var isLink: Bool { mode & UInt32(S_IFMT) == UInt32(S_IFLNK) }

    /// True for a pipe, a socket, or a device, none of which holds a file's bytes.
    var isSpecial: Bool {
      [S_IFIFO, S_IFSOCK, S_IFCHR, S_IFBLK].contains { mode & UInt32(S_IFMT) == UInt32($0) }
    }

    /// True for a folder, a package among them. The stamp of a link is never one.
    public var isFolder: Bool { mode & UInt32(S_IFMT) == UInt32(S_IFDIR) }

    fileprivate var isEmptyFile: Bool { mode & UInt32(S_IFMT) == UInt32(S_IFREG) && size == 0 }
  }

  /// A new file that is not the size of what was written to it, which takes no one's place.
  public struct NotWhole: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? {
      "The new file was not written whole, so nothing was replaced. Try again."
    }
  }

  /// Puts the new file's bytes on its drive before it takes a name, so a crash or a power cut leaves
  /// the name on the old file or on the whole new one. It also brings out a write that a share
  /// refused late.
  ///
  /// `F_FULLFSYNC` is not used. It also waits for the drive to empty its cache, which makes a save
  /// last sooner and costs far more. The barrier keeps the bytes ahead of the rename, and that is
  /// what keeps the file whole.
  static func flushToDrive(
    _ descriptor: Int32, syncing sync: (Int32) -> Int32 = { fsync($0) }
  ) throws {
    while sync(descriptor) != 0 {
      if errno == EINTR { continue }

      // A volume that has no flush saved before there was one here.
      if [ENOTSUP, EOPNOTSUPP, ENOSYS, EINVAL].contains(errno) { break }

      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    // A volume with no barrier, as a network share has none, keeps the plain flush.
    if fcntl(descriptor, F_BARRIERFSYNC) != 0, [EIO, ENOSPC, EDQUOT].contains(errno) {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  /// Throws unless the file holds as many bytes as were written to `handle`.
  private static func requireWhole(_ handle: FileHandle) throws {
    var status = stat()

    guard fstat(handle.fileDescriptor, &status) == 0, try handle.offset() == UInt64(status.st_size)
    else { throw NotWhole() }
  }

  /// Moves a file to a name only while nothing is there. Returns 0, or the error number.
  typealias ExclusiveRename = @Sendable (_ from: URL, _ to: URL) -> Int32

  static let exclusiveRename: ExclusiveRename = { from, to in
    from.withUnsafeFileSystemRepresentation { source in
      to.withUnsafeFileSystemRepresentation { target in
        guard let source, let target else { return EINVAL }

        return renamex_np(source, target, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
      }
    }
  }

  /// Moves a file to a name, over whatever is there. Returns 0, or the error number.
  static let plainRename: ExclusiveRename = { from, to in
    from.withUnsafeFileSystemRepresentation { source in
      to.withUnsafeFileSystemRepresentation { target in
        guard let source, let target else { return EINVAL }

        return Darwin.rename(source, target) == 0 ? 0 : errno
      }
    }
  }

  /// What is at `url` now, unread. A caller takes it as the save panel closes, so a person's
  /// agreement to replace a file covers that file and no later one.
  ///
  /// It runs on a dispatch queue, since the volume may never answer. A name that cannot be looked
  /// at counts as free, and the write then replaces nothing. A folder is seen as a `file` too, with
  /// a stamp that says it is a folder, and no write replaces it. A link is seen as a `link`, with
  /// where it leads, even when nothing is there, so it is never taken for a free name.
  public static func seen(at url: URL) async -> Expected {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(returning: look(at: url, reading: LinkSystem()))
      }
    }
  }

  static func look(at url: URL, reading links: LinkSystem) -> Expected {
    guard let stamp = Stamp(at: url) else { return .nothing }

    // A link that is gone by the time it is followed leaves a stamp that nothing there matches.
    guard stamp.isLink, let link = Link(at: url, reading: links) else { return .file(stamp) }

    return .link(link)
  }

  /// Writes beside `url`, then renames the new file over it. A failure removes the temporary file and
  /// leaves the old file as it was, but for `NotFinished`. For an expectation that recorded a link,
  /// both happen beside the file the link leads to.
  ///
  /// Two writes to one file at once take turns at the replacement. Of two that expected the same
  /// file, or nothing there, one writes and the other fails with `TargetChanged`. It blocks, so a
  /// caller keeps it off the main thread and off Swift's cooperative pool.
  public static func writeSynchronously(
    _ bytes: Data, to url: URL, over expected: Expected
  ) -> Result<Void, any Error> {
    writeSynchronously(to: url, over: expected) { handle in try handle.write(contentsOf: bytes) }
  }

  /// Writes beside `url` through `fill`, which writes the file's bytes to the handle in as many
  /// pieces as it likes, then swaps the new file in. A file too large to hold in memory streams
  /// this way. When `fill` throws, as when its work is cancelled, the temporary file is removed and
  /// the old file stays as it was. A link is followed as the other form follows one.
  public static func writeSynchronously(
    to url: URL, over expected: Expected, _ fill: (FileHandle) throws -> Void
  ) -> Result<Void, any Error> {
    writeSynchronously(to: url, over: expected, replacingIf: { true }, fill)
  }

  static func writeSynchronously(
    to url: URL, over expected: Expected, replacingIf mayReplace: () -> Bool,
    renaming rename: ExclusiveRename = exclusiveRename,
    renamingOver replace: ExclusiveRename = plainRename,
    checkingWrite: (URL) -> Int32 = writeCheck,
    confirming opens: (URL) -> Bool = { openRegularFile($0) != nil }, waiting: () -> Void = {},
    flushing flush: (Int32) throws -> Void = { try flushToDrive($0) },
    links: LinkSystem = LinkSystem(),
    _ fill: (FileHandle) throws -> Void
  ) -> Result<Void, any Error> {
    let manager = FileManager.default
    var staged: URL?

    do {
      // The file to write, which the temporary file, the lock, and the replacement all use. A
      // link's owner is checked before anything is put in the folder it leads to.
      let written = try destination(of: url, over: expected, reading: links)
      let temporary = written.deletingLastPathComponent().appendingPathComponent(
        ".uniterm-\(UUID().uuidString)")

      staged = temporary

      try Data().write(to: temporary, options: .withoutOverwriting)

      let handle = try FileHandle(forWritingTo: temporary)

      do {
        try fill(handle)
        try flush(handle.fileDescriptor)
        try requireWhole(handle)
        try handle.close()
      } catch {
        try? handle.close()
        throw error
      }

      try TargetLocks.shared.holding(written, waiting: waiting) {
        let compared = try compare(expected, with: written, reading: links)

        guard mayReplace() else { throw Declined() }

        // The links and their owner are looked at again, under the lock.
        _ = try destination(of: url, over: expected, reading: links)

        try refuseFolder(at: written)

        if let compared, try isStill(compared, expected, at: written) {
          guard !compared.isSpecial else { throw NotAFile() }

          try requireWritable(written, checkingWrite)
          try carryMetadata(from: written, to: temporary)

          // The last look comes after the copy, which catches a late change of what was copied.
          if try isStill(compared, expected, at: written) {
            try swap(
              temporary, over: written, comparedAs: compared, renaming: replace,
              movingTo: rename, confirming: opens)
            return
          }
        }

        try move(temporary, toFree: written, renaming: rename, overClaim: replace)
      }

      return .success(())
    } catch {
      if let staged, !(error is NotFinished) { try? manager.removeItem(at: staged) }

      return .failure(error)
    }
  }

  /// Where a write over `url` puts its file: `url` itself, or where its link leads.
  private static func destination(
    of url: URL, over expected: Expected, reading links: LinkSystem
  ) throws -> URL {
    switch expected {
    case .link(let seen), .through(let seen, _):
      return try Link.destination(of: url, seenAs: seen, reading: links)

    case .nothing, .bytes, .file, .unreadable:
      return url
    }
  }

  /// The stamp of the file at `url` that is to be replaced, or nil when the name is to be taken
  /// only while it is free. Throws when the file there is not the expected one.
  private static func compare(
    _ expected: Expected, with url: URL, reading links: LinkSystem
  ) throws -> Stamp? {
    try refuseFolder(at: url)

    switch expected {
    case .nothing:
      return nil

    case .through(_, let there):
      return try compare(there, with: url, reading: links)

    case .bytes(let bytes):
      // The bytes are read through a link, so one that appeared is refused first. One that leads
      // nowhere says so, since a caller that was told of a change would look again without end.
      if let link = Link(at: url, reading: links) {
        throw link.dead ?? TargetChanged(appeared: false)
      }

      // Taken before the read, so a write that lands during the read changes it.
      guard let before = Stamp(at: url), holds(bytes, url) else {
        throw TargetChanged(appeared: false)
      }

      return before

    case .file(let seen):
      guard let now = Stamp(at: url) else { return nil }
      guard now == seen else { throw TargetChanged(appeared: false) }

      return seen

    case .unreadable(let seen):
      guard Stamp(at: url) == seen else { throw TargetChanged(appeared: false) }
      guard !seen.isSpecial else { throw NotAFile() }
      guard !reads(url) else { throw TargetChanged(appeared: false) }

      return seen

    case .link(let link):
      guard let seen = link.target else {
        guard Stamp(at: url) == nil else { throw TargetChanged(appeared: true) }

        return nil
      }

      guard let now = Stamp(at: url) else { return nil }
      guard now == seen else { throw TargetChanged(appeared: false) }

      return seen
    }
  }

  private static func refuseFolder(at url: URL) throws {
    if Stamp(at: url)?.isFolder == true { throw FolderThere() }
  }

  /// Asks the system whether the user may write the file. Returns 0, or the error number.
  static func writeCheck(_ url: URL) -> Int32 {
    url.withUnsafeFileSystemRepresentation { path in
      guard let path else { return EINVAL }

      return access(path, W_OK) == 0 ? 0 : errno
    }
  }

  /// Throws unless the check says yes. Any answer but a plain yes keeps the old file, since a share
  /// can answer with an error of its own for a file the user may not write.
  private static func requireWritable(_ url: URL, _ check: (URL) -> Int32) throws {
    switch check(url) {
    case 0: return
    case EACCES, EPERM: throw NotWritable()
    case let code: throw posix(code, at: url)
    }
  }

  /// Renames the finished file over the one it replaces.
  ///
  /// A failure is reported as it is only while the old file is still there. A share's client may
  /// have deleted it first, and the finished file then takes the name only while it is free. When
  /// it cannot, it stays, and `NotFinished` says where.
  private static func swap(
    _ temporary: URL, over url: URL, comparedAs compared: Stamp,
    renaming replace: ExclusiveRename, movingTo rename: ExclusiveRename,
    confirming opens: (URL) -> Bool
  ) throws {
    let finished = Stamp(at: temporary)
    let failed = replace(temporary, url)

    guard failed != 0, !isAt(url, finished) else { return }

    // A share's client can answer a look from what it holds, and an open asks the server. Any
    // doubt keeps the new file.
    if Stamp(at: url) == compared, opens(url) { throw posix(failed, at: url) }

    do {
      try move(temporary, toFree: url, renaming: rename, overClaim: replace)
    } catch {
      guard !isAt(url, finished) else { return }

      throw NotFinished(kept: temporary, reason: String(cString: strerror(failed)))
    }
  }

  /// True when the finished file is the one at the name. A rename can report a failure after it
  /// moved the file.
  private static func isAt(_ url: URL, _ finished: Stamp?) -> Bool {
    guard let finished, let now = Stamp(at: url) else { return false }

    return now.isSameEntry(as: finished)
  }

  /// Why a name that was to be free is not.
  private static func taken(_ url: URL) -> any Error {
    Stamp(at: url)?.isFolder == true ? FolderThere() : TargetChanged(appeared: true)
  }

  /// The last look before the replacement. True when the compared file is still there as it was.
  /// False when a file agreed to unread, or one behind an agreed link, has gone, which leaves the
  /// name free to take. Throws otherwise.
  private static func isStill(_ compared: Stamp, _ expected: Expected, at url: URL) throws -> Bool {
    let now = Stamp(at: url)

    if now == compared { return true }

    if now == nil {
      switch expected {
      case .file, .link: return false
      case .through(_, let there): return try isStill(compared, there, at: url)
      case .nothing, .bytes, .unreadable: break
      }
    }

    throw TargetChanged(appeared: false)
  }

  /// True when `url` is a readable file of exactly `bytes`. It reads at most one byte more than
  /// they are, however large the file has grown.
  private static func holds(_ bytes: Data, _ url: URL) -> Bool {
    guard let handle = openRegularFile(url) else { return false }

    defer { try? handle.close() }

    var found = Data()

    do {
      while found.count <= bytes.count {
        let chunk = try handle.read(upToCount: bytes.count + 1 - found.count) ?? Data()

        if chunk.isEmpty { break }

        found.append(chunk)
      }
    } catch {
      return false
    }

    return found == bytes
  }

  /// True when `url` is a regular file that reads to its end.
  private static func reads(_ url: URL) -> Bool {
    guard let handle = openRegularFile(url) else { return false }

    defer { try? handle.close() }

    do {
      while let chunk = try handle.read(upToCount: 1 << 16), !chunk.isEmpty {}
    } catch {
      return false
    }

    return true
  }

  /// The regular file at `url`, links followed, open for reading, or nil for anything else. The
  /// open does not wait, since that of a pipe otherwise lasts until some program writes to it.
  static func openRegularFile(_ url: URL) -> FileHandle? {
    let descriptor = url.withUnsafeFileSystemRepresentation { path in
      path.map { open($0, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC) } ?? -1
    }

    guard descriptor >= 0 else { return nil }

    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    var status = stat()

    guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return nil }

    // A read that may not block fails for a file that is kept elsewhere and is fetched as it is read.
    _ = fcntl(descriptor, F_SETFL, 0)

    return handle
  }

  /// Moves the finished file to a name that must be free.
  ///
  /// A volume with no exclusive rename, as ExFAT has none, gets the name claimed first: an empty
  /// file that is created only while nothing is there, which the finished file then replaces. What
  /// another program writes over the claim before that rename is overwritten. A crash between the
  /// two leaves the empty file, as does a failed rename whose cleanup fails.
  private static func move(
    _ temporary: URL, toFree url: URL, renaming rename: ExclusiveRename,
    overClaim replaceClaim: ExclusiveRename
  ) throws {
    switch rename(temporary, url) {
    case 0:
      return

    case EEXIST:
      throw taken(url)

    case ENOTSUP, EOPNOTSUPP, EINVAL, ENOSYS:
      let claimed = try claim(url)
      let finished = Stamp(at: temporary)
      let failed = replaceClaim(temporary, url)

      guard failed != 0, !isAt(url, finished) else { return }

      let now = Stamp(at: url)

      // Only the empty file made above is removed, and unlink removes no folder.
      if let now, let claimed, now.isSameEntry(as: claimed), now.isEmptyFile {
        _ = url.withUnsafeFileSystemRepresentation { path in path.map { unlink($0) } }
      }

      throw posix(failed, at: url)

    case let code:
      throw posix(code, at: url)
    }
  }

  /// Creates an empty file at a free name, and returns its stamp when it can be read.
  private static func claim(_ url: URL) throws -> Stamp? {
    let descriptor = url.withUnsafeFileSystemRepresentation { path in
      path.map { open($0, O_WRONLY | O_CREAT | O_EXCL, 0o666) } ?? -1
    }

    guard descriptor >= 0 else {
      let code = errno

      throw code == EEXIST ? taken(url) : posix(code, at: url)
    }

    defer { close(descriptor) }

    var status = stat()

    return fstat(descriptor, &status) == 0 ? Stamp(status) : nil
  }

  /// A failed system call as the error Foundation's own file calls give, so it says its reason.
  static func posix(_ code: Int32, at url: URL) -> any Error {
    let kind: CocoaError.Code

    switch code {
    case ENOSPC, EDQUOT: kind = .fileWriteOutOfSpace
    case EACCES, EPERM: kind = .fileWriteNoPermission
    case EROFS: kind = .fileWriteVolumeReadOnly
    case ENAMETOOLONG: kind = .fileWriteInvalidFileName
    default: kind = .fileWriteUnknown
    }

    var info: [String: Any] = [
      NSFilePathErrorKey: url.path,
      NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(code)),
    ]

    if kind == .fileWriteUnknown {
      info[NSLocalizedDescriptionKey] =
        "The file couldn\u{2019}t be saved: \(String(cString: strerror(code)))."
    }

    return CocoaError(kind, userInfo: info)
  }

  /// Runs `writeSynchronously` on a dispatch queue, not on Swift's cooperative pool. A write
  /// parked on a network mount that never answers then holds no pool thread.
  public static func write(
    _ bytes: Data, to url: URL, over expected: Expected
  ) async -> Result<Void, any Error> {
    await write(bytes, to: url, over: expected, replacingIf: { true })
  }

  /// Writes as `write(_:to:over:)` does, and asks `mayReplace` once the new file is complete and
  /// the target is checked, just before it takes the old one's place. A false answer removes the
  /// temporary file, leaves the old file as it was, and fails with `Declined`.
  ///
  /// `mayReplace` runs on the writing thread. A true answer is the last point at which the caller
  /// can tell the write from one that did not happen.
  public static func write(
    _ bytes: Data, to url: URL, over expected: Expected,
    replacingIf mayReplace: @escaping @Sendable () -> Bool
  ) async -> Result<Void, any Error> {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(
          returning: writeSynchronously(to: url, over: expected, replacingIf: mayReplace) {
            handle in try handle.write(contentsOf: bytes)
          })
      }
    }
  }
}
