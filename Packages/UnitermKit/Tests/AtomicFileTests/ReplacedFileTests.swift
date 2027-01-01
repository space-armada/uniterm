import Foundation
import XCTest

@testable import AtomicFile

/// What a save over an existing file does at the swap, and what the new file takes from the old one.
final class ReplacedFileTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("replaced-file-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try Self.changeAccessList(["-R", "-N"], folder)
    try? FileManager.default.removeItem(at: folder)
  }

  private func file(_ name: String, _ contents: String = "old") throws -> URL {
    let url = folder.appendingPathComponent(name)

    try Data(contents.utf8).write(to: url)

    return url
  }

  private func save(_ url: URL) -> Result<Void, any Error> {
    FileReplacement.writeSynchronously(Data("new".utf8), to: url, over: .bytes(Data("old".utf8)))
  }

  private func save(
    _ url: URL, swapping swap: @escaping FileReplacement.ExclusiveRename
  ) -> Result<Void, any Error> {
    FileReplacement.writeSynchronously(
      to: url, over: .bytes(Data("old".utf8)), replacingIf: { true }, renamingOver: swap,
      { try $0.write(contentsOf: Data("new".utf8)) })
  }

  private func text(_ url: URL) -> String? {
    try? String(contentsOf: url, encoding: .utf8)
  }

  private func status(_ url: URL) -> stat {
    var status = stat()

    XCTAssertEqual(lstat(url.path, &status), 0, url.lastPathComponent)

    return status
  }

  private func leftovers() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
      $0.contains(".uniterm-")
    }
  }

  private static func changeAccessList(_ arguments: [String], _ url: URL) throws {
    let chmod = try Process.run(
      URL(fileURLWithPath: "/bin/chmod"), arguments: arguments + [url.path])

    chmod.waitUntilExit()
    XCTAssertEqual(chmod.terminationStatus, 0, "chmod \(arguments)")
  }

  private func accessList(_ url: URL) -> String? {
    guard let list = acl_get_link_np(url.path, ACL_TYPE_EXTENDED) else { return nil }

    defer { acl_free(UnsafeMutableRawPointer(list)) }

    guard let text = acl_to_text(list, nil) else { return nil }

    defer { acl_free(UnsafeMutableRawPointer(text)) }

    return String(cString: text)
  }

  private func attribute(_ name: String, _ url: URL) -> String? {
    var bytes = [UInt8](repeating: 0, count: 256)
    let count = getxattr(url.path, name, &bytes, bytes.count, 0, XATTR_NOFOLLOW)

    return count < 0 ? nil : String(decoding: bytes.prefix(count), as: UTF8.self)
  }

  private func setAttribute(_ name: String, _ value: [UInt8], _ url: URL) {
    XCTAssertEqual(setxattr(url.path, name, value, value.count, 0, XATTR_NOFOLLOW), 0, name)
  }

  // MARK: The swap

  /// Catches a save that replaces a file by any call but one rename over its name. The system's own
  /// replace call leaves the name empty for a moment, which no test can see every time.
  func testAnExistingFileIsReplacedByOneRenameOverIt() throws {
    let url = try file("map.geojson")
    XCTAssertEqual(chmod(url.path, 0o640), 0)

    nonisolated(unsafe) var swaps: [(target: String?, staged: String?, mode: mode_t)] = []

    let result = save(url) { from, to in
      var staged = stat()
      lstat(from.path, &staged)
      swaps.append(
        (
          try? String(contentsOf: to, encoding: .utf8),
          try? String(contentsOf: from, encoding: .utf8), staged.st_mode & 0o7777
        ))

      return FileReplacement.plainRename(from, to)
    }

    try result.get()
    XCTAssertEqual(swaps.count, 1)
    XCTAssertEqual(swaps.first?.target, "old")
    XCTAssertEqual(swaps.first?.staged, "new")
    XCTAssertEqual(swaps.first?.mode, 0o640)
    XCTAssertEqual(text(url), "new")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a failed swap that damages the old file, leaves the staged one, or reports success.
  func testAFailedSwapKeepsTheEarlierFile() throws {
    let url = try file("map.geojson")

    let result = save(url) { _, _ in EIO }

    guard case .failure(let error) = result else { return XCTFail("the failed swap passed") }

    XCTAssertEqual((error as? CocoaError)?.code, .fileWriteUnknown, "\(error)")
    XCTAssertEqual(text(url), "old")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a swap that reports a failure after it moved the file being said to have failed.
  func testASwapThatMovedTheFileSucceedsWhateverItReports() throws {
    let url = try file("map.geojson")

    try save(url) { from, to in
      _ = FileReplacement.plainRename(from, to)
      return EIO
    }.get()

    XCTAssertEqual(text(url), "new")
  }

  /// Catches a folder that appears after the last look losing the new file, since the old one is no
  /// longer at the name.
  func testAFolderThatAppearsAtTheSwapIsKeptAndSoIsTheNewFile() throws {
    let url = try file("map.geojson")

    let result = save(url) { from, to in
      _ = try? FileManager.default.removeItem(at: to)
      _ = try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: false)

      return FileReplacement.plainRename(from, to)
    }

    XCTAssertThrowsError(try result.get())
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.path), [])
    try assertTheNewFileIsKept(namedBy: result)
  }

  /// Catches a look answered from what a share's client holds, which would remove the new file
  /// after the old one is gone from the server.
  func testAFailedSwapThatCannotConfirmTheOldFileKeepsTheNewOne() throws {
    let url = try file("map.geojson")

    let result = FileReplacement.writeSynchronously(
      to: url, over: .bytes(Data("old".utf8)), replacingIf: { true },
      renamingOver: { _, _ in EIO }, confirming: { _ in false },
      { try $0.write(contentsOf: Data("new".utf8)) })

    XCTAssertEqual(text(url), "old")
    try assertTheNewFileIsKept(namedBy: result)
  }

  // MARK: A swap that fails with the old file gone

  /// A rename as macOS's SMB client does it: the old file is deleted, and the rename that follows
  /// fails. Later calls are plain renames.
  private func deletingThenFailing(
    _ leaving: @escaping @Sendable (URL) -> Void = { _ in }
  ) -> FileReplacement.ExclusiveRename {
    nonisolated(unsafe) var calls = 0

    return { from, to in
      calls += 1

      guard calls == 1 else { return FileReplacement.plainRename(from, to) }

      _ = try? FileManager.default.removeItem(at: to)
      leaving(to)

      return EIO
    }
  }

  private func assertTheNewFileIsKept(
    namedBy result: Result<Void, any Error>, line: UInt = #line
  ) throws {
    guard case .failure(let error) = result else {
      return XCTFail("the save passed", line: line)
    }

    let kept = try leftovers()

    XCTAssertEqual(kept.count, 1, "\(kept)", line: line)

    guard let name = kept.first else { return }

    let staged = folder.appendingPathComponent(name)

    XCTAssertEqual(text(staged), "new", line: line)
    XCTAssertTrue(
      error.localizedDescription.contains(staged.path), error.localizedDescription, line: line)
  }

  /// Catches a failed rename that had already deleted the old file, after which removing the staged
  /// file loses both versions. The name is free, so the new file takes it.
  func testARenameThatDeletedTheOldFileAndFailedStillSaves() throws {
    let url = try file("map.geojson")

    try save(url, swapping: deletingThenFailing()).get()

    XCTAssertEqual(text(url), "new")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a recovery that replaces a file another program made at the name, or that removes the
  /// only copy of the new bytes because it could not use the name.
  func testAFileMadeAtTheNameAfterTheOldOneWentIsLeftAndTheNewFileKept() throws {
    let url = try file("map.geojson")

    let result = save(
      url, swapping: deletingThenFailing { try? Data("theirs".utf8).write(to: $0) })

    XCTAssertEqual(text(url), "theirs")
    try assertTheNewFileIsKept(namedBy: result)
  }

  /// Catches a recovery that needs an exclusive rename, which an SMB share does not have.
  func testAVolumeWithNoExclusiveRenameStillRecovers() throws {
    let url = try file("map.geojson")

    try FileReplacement.writeSynchronously(
      to: url, over: .bytes(Data("old".utf8)), replacingIf: { true },
      renaming: { _, _ in ENOTSUP }, renamingOver: deletingThenFailing(),
      { try $0.write(contentsOf: Data("new".utf8)) }
    ).get()

    XCTAssertEqual(text(url), "new")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a lost connection after the delete, when no later step works either. The new file
  /// stays, and the empty file that claimed the name does not.
  func testARecoveryThatAlsoFailsKeepsTheNewFile() throws {
    let url = try file("map.geojson")

    let result = FileReplacement.writeSynchronously(
      to: url, over: .bytes(Data("old".utf8)), replacingIf: { true },
      renaming: { _, _ in ENOTSUP },
      renamingOver: { _, to in
        _ = try? FileManager.default.removeItem(at: to)

        return EIO
      },
      { try $0.write(contentsOf: Data("new".utf8)) })

    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    try assertTheNewFileIsKept(namedBy: result)
  }

  /// Catches a rename over a pipe the person agreed to replace, which a rename alone allows.
  func testAPipeAgreedToUnreadIsLeft() async throws {
    let pipe = folder.appendingPathComponent("map.geojson")
    XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)

    let expected = await FileReplacement.seen(at: pipe)

    let result = FileReplacement.writeSynchronously(Data("new".utf8), to: pipe, over: expected)

    guard case .failure(let error) = result else { return XCTFail("replaced a pipe") }

    XCTAssertTrue(error is FileReplacement.NotAFile, "\(error)")
    XCTAssertEqual(status(pipe).st_mode & S_IFMT, S_IFIFO)
    XCTAssertEqual(try leftovers(), [])
  }

  // MARK: The write check

  /// Catches a save that goes ahead when the check answers with anything but yes. A share was seen
  /// to answer "no such file" for another user's file, which a rename then replaced.
  func testOnlyAYesFromTheWriteCheckLetsASaveThrough() throws {
    for (code, refused) in [(EACCES, true), (EPERM, true), (ENOENT, false), (EIO, false)] {
      let url = try file("checked-\(code).txt")

      let result = FileReplacement.writeSynchronously(
        to: url, over: .bytes(Data("old".utf8)), replacingIf: { true },
        checkingWrite: { _ in code },
        { try $0.write(contentsOf: Data("new".utf8)) })

      guard case .failure(let error) = result else { return XCTFail("\(code): the save passed") }

      XCTAssertEqual(error is FileReplacement.NotWritable, refused, "\(code): \(error)")

      if !refused {
        let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError

        XCTAssertEqual(cause?.code, Int(code), "\(error)")
      }

      XCTAssertEqual(text(url), "old")
    }

    XCTAssertEqual(try leftovers(), [])
  }

  // MARK: What the new file takes

  /// Catches a copy that drops an ordinary attribute, or carries one the system ties to the old
  /// contents, which would have the new bytes read by the old encoding, or held in quarantine.
  func testOrdinaryAttributesCarryOverAndTiedOnesAreDropped() throws {
    let url = try file("notes.txt")
    let value = Array("utf-16;10".utf8)
    let ordinary = ["user.mine", "com.apple.metadata:_kMDItemUserTags"]
    let tied = [
      "com.apple.TextEncoding", "com.apple.quarantine", "com.apple.ResourceFork", "user.tied#C",
      "user.never#N",
    ]

    for name in ordinary { setAttribute(name, value, url) }
    for name in tied where name != "com.apple.quarantine" { setAttribute(name, value, url) }

    setAttribute("com.apple.quarantine", Array("0081;0;Safari;".utf8), url)

    var finderInfo = [UInt8](repeating: 0, count: 32)
    finderInfo[0] = 0x54
    setAttribute("com.apple.FinderInfo", finderInfo, url)

    try save(url).get()

    for name in ordinary { XCTAssertEqual(attribute(name, url), "utf-16;10", name) }
    for name in tied + ["com.apple.FinderInfo"] { XCTAssertNil(attribute(name, url), name) }
  }

  /// Catches a copy that changes the mode, loses the creation time, or keeps the old modification
  /// time.
  func testModeAndTimesAndFlagsOfTheNewFile() throws {
    let url = try file("shot.png")
    var past = [timeval(tv_sec: 1_000_000_000, tv_usec: 0)]
    past.append(past[0])

    // A modification time before the creation time takes the creation time back with it.
    XCTAssertEqual(utimes(url.path, past), 0)
    XCTAssertEqual(chmod(url.path, 0o1755), 0)

    let before = time(nil)

    try save(url).get()

    let after = status(url)

    XCTAssertEqual(after.st_mode & 0o7777, 0o1755)
    XCTAssertEqual(after.st_birthtimespec.tv_sec, 1_000_000_000)
    XCTAssertGreaterThanOrEqual(after.st_mtimespec.tv_sec, before - 1)
  }

  /// Catches a save that shows a file its owner had hidden, by the flag or by the Finder's own bit,
  /// which the file system mirrors to the flag, or that hides one that was in view.
  func testTheHiddenFlagCarriesOverAndIsNotGained() throws {
    let flagged = try file("flagged.txt")
    let marked = try file("marked.txt")
    let shown = try file("shown.txt")
    XCTAssertEqual(chflags(flagged.path, UInt32(UF_HIDDEN)), 0)

    var finderInfo = [UInt8](repeating: 0, count: 32)
    finderInfo[8] = 0x40
    setAttribute("com.apple.FinderInfo", finderInfo, marked)
    XCTAssertNotEqual(status(marked).st_flags & UInt32(UF_HIDDEN), 0)

    for url in [flagged, marked, shown] { try save(url).get() }

    XCTAssertNotEqual(status(flagged).st_flags & UInt32(UF_HIDDEN), 0)
    XCTAssertNotEqual(status(marked).st_flags & UInt32(UF_HIDDEN), 0)
    XCTAssertEqual(status(shown).st_flags & UInt32(UF_HIDDEN), 0)
  }

  /// Catches a save that loses the mark that keeps a document's identifier.
  func testTheDocumentMarkCarriesOver() throws {
    let url = try file("tracked.txt")
    XCTAssertEqual(chflags(url.path, UInt32(UF_TRACKED)), 0)

    try save(url).get()

    XCTAssertNotEqual(status(url).st_flags & UInt32(UF_TRACKED), 0)
  }

  /// Catches a new file that keeps its folder's group although the old one had another.
  func testTheGroupCarriesOver() throws {
    let url = try file("grouped.txt")
    let everyone: gid_t = 12

    XCTAssertNotEqual(status(url).st_gid, everyone)
    XCTAssertEqual(chown(url.path, uid_t.max, everyone), 0)

    try save(url).get()

    XCTAssertEqual(status(url).st_gid, everyone)
  }

  /// Catches a save that fails because the old file's group is one the user cannot give a file.
  func testAFileOfAGroupTheUserIsNotInStillSaves() throws {
    let made = URL(fileURLWithPath: "/private/tmp/replaced-file-\(UUID().uuidString)")
    try Data("old".utf8).write(to: made)
    defer { try? FileManager.default.removeItem(at: made) }

    let group = status(made).st_gid
    var groups = [gid_t](repeating: 0, count: 128)
    let count = getgroups(Int32(groups.count), &groups)

    try XCTSkipIf(groups.prefix(Int(count)).contains(group), "the user is in group \(group)")

    let url = folder.appendingPathComponent("foreign.txt")
    try FileManager.default.moveItem(at: made, to: url)
    XCTAssertEqual(status(url).st_gid, group)

    try save(url).get()

    XCTAssertEqual(text(url), "new")
    XCTAssertNotEqual(status(url).st_gid, group)
  }

  /// Catches a copy that loses the access list, or one that forbids the rest of the copy because it
  /// went on too early.
  func testTheAccessListCarriesOver() throws {
    let url = try file("listed.txt")
    setAttribute("user.mine", Array("kept".utf8), url)
    try Self.changeAccessList(["+a", "everyone deny writeattr,writeextattr,chown"], url)

    let list = try XCTUnwrap(accessList(url))

    try save(url).get()

    XCTAssertEqual(accessList(url), list)
    XCTAssertEqual(attribute("user.mine", url), "kept")
    XCTAssertEqual(text(url), "new")
  }

  /// Catches a new file that takes an entry its folder hands down, which the old file did not have,
  /// whether the old file had a list of its own or none. One of the entries would forbid the copy
  /// and the swap.
  func testTheNewFileTakesNoEntryFromItsFolder() throws {
    let plain = try file("plain.txt")
    let listed = try file("listed.txt")
    try Self.changeAccessList(["+a", "everyone deny chown"], listed)

    let list = try XCTUnwrap(accessList(listed))

    try Self.changeAccessList(
      ["+a", "everyone deny delete,writeattr,writeextattr,file_inherit,only_inherit"], folder)

    try save(plain).get()
    try save(listed).get()

    XCTAssertNil(accessList(plain))
    XCTAssertEqual(accessList(listed), list)
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a save that goes ahead without the metadata of a file it cannot read it from.
  func testAFileWhoseAttributesCannotBeReadIsKept() throws {
    let url = try file("sealed.txt")
    XCTAssertEqual(chmod(url.path, 0o200), 0)

    let result = FileReplacement.writeSynchronously(
      Data("new".utf8), to: url, over: .unreadable(try stamp(url)))

    guard case .failure(let error) = result else { return XCTFail("replaced it") }

    XCTAssertEqual((error as? CocoaError)?.code, .fileWriteNoPermission, "\(error)")
    XCTAssertFalse(error is FileReplacement.NotWritable)
    XCTAssertEqual(chmod(url.path, 0o600), 0)
    XCTAssertEqual(text(url), "old")
    XCTAssertEqual(try leftovers(), [])
  }

  private func stamp(_ url: URL) throws -> FileReplacement.Stamp {
    FileReplacement.Stamp(status(url))
  }
}
