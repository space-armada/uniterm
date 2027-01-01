import Foundation

/// What the new file takes from the one it replaces: the mode, the group, the access list, the
/// attributes that are not tied to the old contents, the creation time, the mark that keeps a
/// document's identifier, and the hidden flag. All but that flag is what the system's own replace
/// call carries, which leaves the name empty for a moment and so is not used.
///
/// The rest of the old file is dropped, and the modification time stays that of the write.
extension FileReplacement {
  /// Puts the metadata of the file at `old` on the finished file at `staged`. Throws when the mode,
  /// the group, the access list, or an attribute cannot be carried, so no save drops one unsaid. A
  /// volume that has no such thing has nothing to carry.
  static func carryMetadata(from old: URL, to staged: URL) throws {
    var status = stat()

    guard lstat(old.path, &status) == 0 else { throw posix(errno, at: old) }

    let descriptor = open(staged.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)

    guard descriptor >= 0 else { throw posix(errno, at: old) }

    defer { close(descriptor) }

    // An entry the folder handed down is not the old file's, and could forbid what follows.
    try dropAccessList(of: descriptor, at: old)

    try carryGroup(status.st_gid, to: descriptor, at: old)
    try carryAttributes(from: old, to: descriptor)
    carryCreationTime(status.st_birthtimespec, to: descriptor)
    try carryMode(status.st_mode, to: descriptor, at: old)
    carryFlags(status.st_flags, to: descriptor)

    // Last, since the list may forbid any of the changes above.
    try carryAccessList(from: old, to: descriptor)
  }

  private static let unsupported = [ENOTSUP, EOPNOTSUPP]

  private static func status(of descriptor: Int32, at url: URL) throws -> stat {
    var status = stat()

    guard fstat(descriptor, &status) == 0 else { throw posix(errno, at: url) }

    return status
  }

  private static func dropAccessList(of descriptor: Int32, at url: URL) throws {
    guard let list = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) else { return }

    acl_free(UnsafeMutableRawPointer(list))

    guard let empty = acl_init(1) else { throw posix(errno, at: url) }

    defer { acl_free(UnsafeMutableRawPointer(empty)) }

    guard acl_set_fd_np(descriptor, empty, ACL_TYPE_EXTENDED) == 0 || unsupported.contains(errno)
    else { throw posix(errno, at: url) }
  }

  /// A user can give a file only a group they are in. The new file of any other keeps the group its
  /// folder gave it, as the system's replace call leaves it.
  private static func carryGroup(_ group: gid_t, to descriptor: Int32, at url: URL) throws {
    guard try status(of: descriptor, at: url).st_gid != group else { return }

    guard fchown(descriptor, uid_t.max, group) == 0 || (unsupported + [EPERM]).contains(errno)
    else { throw posix(errno, at: url) }
  }

  private static func carryMode(_ mode: mode_t, to descriptor: Int32, at url: URL) throws {
    guard try status(of: descriptor, at: url).st_mode & 0o7777 != mode & 0o7777 else { return }

    guard fchmod(descriptor, mode & 0o7777) == 0 || unsupported.contains(errno)
    else { throw posix(errno, at: url) }
  }

  private static func carryAttributes(from old: URL, to descriptor: Int32) throws {
    for name in try attributeNames(of: old) {
      // The system says which attributes belong to the old contents and not to the file.
      guard
        xattr_preserve_for_intent(name, xattr_operation_intent_t(XATTR_OPERATION_INTENT_SAVE))
          != 0
      else { continue }

      guard let value = try attribute(name, of: old) else { continue }

      let set = value.withUnsafeBytes {
        fsetxattr(descriptor, name, $0.baseAddress, $0.count, 0, 0)
      }

      if set == 0 || unsupported.contains(errno) { continue }

      // The system keeps some of its own attributes to itself, and gives the new file what it will.
      if errno == EPERM, String(cString: name).hasPrefix("com.apple.") { continue }

      throw posix(errno, at: old)
    }
  }

  private static func attributeNames(of url: URL) throws -> [[CChar]] {
    let length = listxattr(url.path, nil, 0, XATTR_NOFOLLOW)

    if length == 0 || (length < 0 && unsupported.contains(errno)) { return [] }

    guard length > 0 else { throw posix(errno, at: url) }

    var names = [CChar](repeating: 0, count: length)
    let read = listxattr(url.path, &names, names.count, XATTR_NOFOLLOW)

    guard read >= 0 else { throw posix(errno, at: url) }

    return names.prefix(read).split(separator: 0).map { Array($0) + [0] }
  }

  /// The attribute's value, or nil when it has gone since it was listed.
  private static func attribute(_ name: [CChar], of url: URL) throws -> [UInt8]? {
    let length = getxattr(url.path, name, nil, 0, 0, XATTR_NOFOLLOW)

    if length < 0 && errno == ENOATTR { return nil }

    guard length >= 0 else { throw posix(errno, at: url) }

    var value = [UInt8](repeating: 0, count: length)
    let read = value.withUnsafeMutableBytes {
      getxattr(url.path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
    }

    guard read >= 0 else { throw posix(errno, at: url) }

    return Array(value.prefix(read))
  }

  /// A volume that will not set a creation time keeps the new file's own, and the save goes on.
  private static func carryCreationTime(_ time: timespec, to descriptor: Int32) {
    var list = attrlist()
    list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    list.commonattr = attrgroup_t(ATTR_CMN_CRTIME)

    var time = time

    _ = fsetattrlist(descriptor, &list, &time, MemoryLayout<timespec>.size, 0)
  }

  /// A file the system tracks keeps its document identifier across a save, and a hidden file stays
  /// hidden. The flag covers the Finder's own invisible bit, which the file system mirrors to it. No
  /// other flag carries over, and a volume that will not set these does not fail the save.
  private static func carryFlags(_ flags: UInt32, to descriptor: Int32) {
    let carried = flags & UInt32(UF_TRACKED | UF_HIDDEN)
    var now = stat()

    guard carried != 0, fstat(descriptor, &now) == 0 else { return }

    _ = fchflags(descriptor, now.st_flags | carried)
  }

  private static func carryAccessList(from old: URL, to descriptor: Int32) throws {
    guard let list = acl_get_link_np(old.path, ACL_TYPE_EXTENDED) else {
      // No list, or a volume with none.
      guard (unsupported + [ENOENT]).contains(errno) else { throw posix(errno, at: old) }

      return
    }

    defer { acl_free(UnsafeMutableRawPointer(list)) }

    guard acl_set_fd_np(descriptor, list, ACL_TYPE_EXTENDED) == 0 || unsupported.contains(errno)
    else { throw posix(errno, at: old) }
  }
}
