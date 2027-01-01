import Foundation
import PathNames

/// A save whose chosen name is a symbolic link writes the file the link leads to and keeps the
/// link, or creates that file when it is missing. Every link of the chain must be the user's own, so
/// a link planted in a shared folder cannot aim a save elsewhere. Folder links earlier in a path are
/// followed with no such check, as in any path.
extension FileReplacement {
  /// A link at a chosen name, as it was seen: each link of its chain, and where the chain leads.
  public struct Link: Sendable, Equatable {
    struct Hop: Sendable, Equatable {
      var stamp: Stamp
      var owner: uid_t
      var text: [UInt8]
    }

    /// Why a chain cannot be followed.
    enum Stop: Sendable, Equatable {
      case endless
      case unreadable(Int32)
      case changed

      /// A link's text names a folder, by a last `/`, `.`, or `..`.
      case folder
    }

    var hops: [Hop] = []

    /// Where the chain ends, with that folder's links resolved.
    var destination = URL(fileURLWithPath: "/")

    /// The entry at the destination, or nil when there is none.
    public internal(set) var target: Stamp?

    var stop: Stop?

    /// True when a link of the chain belongs to another user.
    var isAnothers = false
  }

  /// What the look at a link asks of the system. A test replaces these, since it cannot make a link
  /// that another user owns, nor a volume that refuses to open one.
  struct LinkSystem: Sendable {
    var user: uid_t = geteuid()

    var owner: @Sendable (_ path: String, _ status: stat) -> uid_t = { _, status in status.st_uid }

    /// Opens a link itself. The open does not wait, since a pipe may have taken the link's place.
    var open: @Sendable (_ path: String) -> Int32 = {
      Darwin.open($0, O_RDONLY | O_SYMLINK | O_NONBLOCK | O_NOCTTY | O_CLOEXEC)
    }

    var readLink: @Sendable (_ path: String) -> Result<[UInt8], POSIXError> = { path in
      var bytes = [UInt8](repeating: 0, count: Int(PATH_MAX))
      let count = bytes.withUnsafeMutableBytes { readlink(path, $0.baseAddress, $0.count) }

      guard count > 0 else { return .failure(POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)) }

      return .success(Array(bytes.prefix(count)))
    }
  }

  /// A write whose name is a link that another user owns, or leads through one. Asking again about
  /// the same name cannot help, so it is not a `TargetChanged`. So it is for the other refusals of a
  /// link.
  public struct AnotherUsersLink: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? {
      "That name is a link that belongs to another user, or leads through one, so nothing was "
        + "replaced. Choose another name."
    }
  }

  /// A write whose name is a link that leads to more links than the system follows.
  public struct EndlessLink: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? {
      "That name is a link that never ends at a file, so nothing was replaced. Choose another name."
    }
  }

  /// A write whose name is a link that the file system will not read.
  public struct UnreadableLink: Error, LocalizedError, Equatable, Sendable {
    public var code: Int32

    public var errorDescription: String? {
      "That name is a link that could not be read (\(String(cString: strerror(code)))), so nothing "
        + "was replaced. Choose another name."
    }
  }

  /// A write whose name is a link into a folder that is not there. No folder is made for it.
  public struct MissingLinkFolder: Error, LocalizedError, Equatable, Sendable {
    public var errorDescription: String? {
      "That name is a link into a folder that is not there, so nothing was replaced. Choose "
        + "another name."
    }
  }
}

extension FileReplacement.Link {
  private enum Entry {
    case missing
    case other(FileReplacement.Stamp)
    case link(Hop, Stop?)
    case failed(Int32)
  }

  /// The link at `url`, followed to its end, or nil when the entry there is not a link. It asks the
  /// file system, which may never answer.
  init?(at url: URL, reading system: FileReplacement.LinkSystem) {
    var path = Self.withoutLastSlashes(
      url.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } } ?? url.path)

    walking: while true {
      switch Self.entry(at: path, reading: system) {
      case .link(let hop, let failure):
        guard hops.count < AtomicFile.linkLimit else {
          stop = .endless
          break walking
        }

        hops.append(hop)

        if let failure {
          stop = failure
          break walking
        }

        let text = String(decoding: hop.text, as: UTF8.self)
        let joined = PathNames.isAbsolute(text) ? text : AtomicFile.split(path).folder + text

        path = Self.withoutLastSlashes(joined)

        // A last slash leaves an empty last name.
        if ["", ".", ".."].contains(PathNames.keepingEmpty(text).last ?? "") {
          stop = .folder
          break walking
        }

      case .other(let stamp):
        target = stamp
        break walking

      case .missing:
        break walking

      case .failed(let code):
        stop = .unreadable(code)
        break walking
      }
    }

    guard !hops.isEmpty else { return nil }

    isAnothers = hops.contains { $0.owner != system.user }
    destination = AtomicFile.inResolvedFolder(path)
  }

  private static func withoutLastSlashes(_ path: String) -> String {
    var path = path

    while path.utf8.count > 1, path.utf8.last == UInt8(ascii: "/") { path.removeLast() }

    return path
  }

  /// A link is opened, so its owner and its text are those of one link. A volume that will not open
  /// one has them read by name instead, and the link must be the same before and after.
  private static func entry(at path: String, reading system: FileReplacement.LinkSystem) -> Entry {
    var status = stat()

    guard lstat(path, &status) == 0 else {
      return [ENOENT, ENOTDIR].contains(errno) ? .missing : .failed(errno)
    }

    guard status.st_mode & S_IFMT == S_IFLNK else { return .other(.init(status)) }

    if let hop = opened(at: path, reading: system) { return .link(hop, nil) }

    let text = system.readLink(path)
    var after = stat()
    var hop = Hop(
      stamp: .init(status), owner: system.owner(path, status), text: [])

    guard lstat(path, &after) == 0, FileReplacement.Stamp(after) == hop.stamp,
      after.st_uid == status.st_uid
    else { return .link(hop, .changed) }

    switch text {
    case .success(let bytes):
      hop.text = bytes
      return .link(hop, nil)

    case .failure(let error):
      return .link(hop, .unreadable(error.code.rawValue))
    }
  }

  private static func opened(at path: String, reading system: FileReplacement.LinkSystem) -> Hop? {
    let descriptor = system.open(path)

    guard descriptor >= 0 else { return nil }

    defer { close(descriptor) }

    var status = stat()

    guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFLNK else { return nil }

    var bytes = [UInt8](repeating: 0, count: Int(PATH_MAX))
    let count = bytes.withUnsafeMutableBytes { freadlink(descriptor, $0.baseAddress, $0.count) }

    guard count > 0 else { return nil }

    return Hop(
      stamp: .init(status), owner: system.owner(path, status), text: Array(bytes.prefix(count)))
  }

  /// True when no write goes through this chain, whatever a person answers about it, so there is
  /// nothing to ask them. The write says why. A chain that changed while it was read is not one,
  /// since the next look may follow it.
  public var isRefused: Bool {
    isAnothers || (stop != nil && stop != .changed) || target?.isFolder == true
      || target?.isSpecial == true
  }

  /// Why the chain cannot be followed to a file, whoever owns its links.
  var dead: (any Error)? {
    switch stop {
    case nil: return nil
    case .endless: return FileReplacement.EndlessLink()
    case .unreadable(let code): return FileReplacement.UnreadableLink(code: code)
    case .changed: return FileReplacement.TargetChanged(appeared: false)

    case .folder:
      var status = stat()
      let isFolder = stat(destination.path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR

      return isFolder ? FileReplacement.FolderThere() : FileReplacement.MissingLinkFolder()
    }
  }

  /// Where a save over the link at `url` writes, when the chain is the one `seen` and may be
  /// followed. Throws otherwise.
  static func destination(
    of url: URL, seenAs seen: Self, reading system: FileReplacement.LinkSystem
  ) throws -> URL {
    guard let now = Self(at: url, reading: system) else {
      throw FileReplacement.TargetChanged(appeared: false)
    }

    guard !now.isAnothers else { throw FileReplacement.AnotherUsersLink() }

    if let dead = now.dead { throw dead }

    guard now.hops == seen.hops, now.destination == seen.destination else {
      throw FileReplacement.TargetChanged(appeared: false)
    }

    if now.target?.isFolder == true { throw FileReplacement.FolderThere() }
    if now.target?.isSpecial == true { throw FileReplacement.NotAFile() }

    var status = stat()

    guard stat(now.destination.deletingLastPathComponent().path, &status) == 0 else {
      let code = errno

      guard [ENOENT, ENOTDIR].contains(code) else {
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
      }

      throw FileReplacement.MissingLinkFolder()
    }

    guard status.st_mode & S_IFMT == S_IFDIR else { throw FileReplacement.MissingLinkFolder() }

    return now.destination
  }
}
