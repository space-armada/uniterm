import Darwin
import Foundation

/// The file handling the stores share: the trust stores and the browser's HSTS file. Each store
/// keeps its own format and its own errors. The helpers report a failure as the text a store wraps
/// in its own error type.
public enum LockedFile {
  /// Which file a read's bytes came from: its device, its inode, and its modification time in
  /// nanoseconds, all from the descriptor the read used.
  ///
  /// A write that replaces the file by rename gives it a new inode, and APFS does not reuse inode
  /// numbers. Two reads with equal identities read the same file, even when another writer left
  /// the same bytes in between.
  public struct FileIdentity: Equatable, Sendable {
    public var device: Int64
    public var inode: UInt64
    public var modified: Int64

    init(_ info: stat) {
      device = Int64(info.st_dev)
      inode = UInt64(info.st_ino)
      modified = Int64(info.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_mtimespec.tv_nsec)
    }
  }

  /// Reads at most one byte past `maxBytes`, so a huge file is refused without reading it all. Only
  /// a regular file is read. The open never waits, so a FIFO or a device in the file's place
  /// cannot hold the lock that every other read needs.
  ///
  /// A missing file throws `CocoaError(.fileReadNoSuchFile)`, so a caller can tell it from a
  /// failure. Any other failure throws `fail` with a message.
  public static func readBounded(
    _ url: URL, maxBytes: Int, fail: (String) -> any Error
  ) throws -> Data {
    try readBoundedWithIdentity(url, maxBytes: maxBytes, fail: fail).data
  }

  /// The identity of the regular file at `url`, or nil when there is none. A writer that just
  /// replaced the file under the lock reads its own file's identity this way.
  public static func identity(of url: URL) -> FileIdentity? {
    let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)

    guard descriptor >= 0 else { return nil }

    defer { close(descriptor) }

    var info = stat()

    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }

    return FileIdentity(info)
  }

  /// `readBounded`, with the identity of the file the bytes came from.
  public static func readBoundedWithIdentity(
    _ url: URL, maxBytes: Int, fail: (String) -> any Error
  ) throws -> (data: Data, identity: FileIdentity) {
    try withOpenFile(url, fail: fail) { identity, readAt in
      (try readBounded(readAt, maxBytes: maxBytes), identity)
    }
  }

  /// Reads `count` bytes of one open file from `offset`. Fewer bytes, or none, mean the file ends
  /// there. It throws when the read fails.
  public typealias ReadAt = (_ offset: Int, _ count: Int) throws -> [UInt8]

  /// Opens the regular file at `url` once, and runs `body` with its identity and a reader of that
  /// file at any offset. Every read in `body` reads the one file that was opened, even when another
  /// writer puts a new file at the path meanwhile. The open never waits, as in `readBounded`.
  ///
  /// A file cut short while open only reads short. A missing file throws
  /// `CocoaError(.fileReadNoSuchFile)`. Any other failure throws `fail` with a message.
  public static func withOpenFile<T>(
    _ url: URL, fail: (String) -> any Error,
    _ body: (_ identity: FileIdentity, _ readAt: ReadAt) throws -> T
  ) throws -> T {
    let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)

    guard descriptor >= 0 else {
      if errno == ENOENT { throw CocoaError(.fileReadNoSuchFile) }

      throw fail("cannot open \(url.path): \(String(cString: strerror(errno)))")
    }

    defer { close(descriptor) }

    var info = stat()

    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
      throw fail("\(url.path) is not a regular file")
    }

    func readAt(_ offset: Int, _ count: Int) throws -> [UInt8] {
      var buffer = [UInt8](repeating: 0, count: count)

      while true {
        let read = buffer.withUnsafeMutableBytes {
          pread(descriptor, $0.baseAddress, count, off_t(offset))
        }

        if read < 0, errno == EINTR { continue }

        guard read >= 0 else {
          throw ReadFailure(message: "cannot read \(url.path): \(String(cString: strerror(errno)))")
        }

        return Array(buffer.prefix(read))
      }
    }

    // The reader cannot capture `fail`, so its failure is carried out of `body` and wrapped here.
    do {
      return try body(FileIdentity(info), readAt)
    } catch let failure as ReadFailure {
      throw fail(failure.message)
    }
  }

  private struct ReadFailure: Error {
    let message: String
  }

  /// Reads from the start of a file through `readAt`, at most one 64 KiB chunk past `maxBytes`, so
  /// a huge file is refused without reading it all.
  public static func readBounded(_ readAt: ReadAt, maxBytes: Int) throws -> Data {
    var data = Data()

    while data.count <= maxBytes {
      let chunk = try readAt(data.count, 64 * 1024)

      if chunk.isEmpty { break }

      data.append(contentsOf: chunk)
    }

    return data
  }

  /// Runs `body` while holding an exclusive `flock` on the lock file at `lockURL`. The caller makes
  /// the folder first.
  public static func locked<T>(
    at lockURL: URL, fail: (String) -> any Error, _ body: () throws -> T
  ) throws -> T {
    let descriptor = open(lockURL.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)

    guard descriptor >= 0 else {
      throw fail("cannot open \(lockURL.path): \(String(cString: strerror(errno)))")
    }

    defer { close(descriptor) }

    while flock(descriptor, LOCK_EX) != 0 {
      guard errno == EINTR else {
        throw fail("cannot lock \(lockURL.path): \(String(cString: strerror(errno)))")
      }
    }

    defer { flock(descriptor, LOCK_UN) }

    return try body()
  }
}
