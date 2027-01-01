import Foundation
import PathNames

extension AtomicFile {
  /// As many links as the system follows before it gives up.
  static let linkLimit = 32

  /// Where the chain of links at `path` ends, or the last name reached when it does not end. A link
  /// to a name where nothing is gives that name.
  ///
  /// Only the last name of each step is looked at, and it changes only by reading a link. While a
  /// file is swapped onto a name, `resolvingSymlinksInPath` can answer with the staged file's name.
  ///
  /// A relative link is joined to its own folder as text, and nothing is collapsed. A `..` after a
  /// link to a folder leads from where that link goes, which only the file system knows.
  ///
  /// It asks the file system, which may never answer.
  public static func followingLinks(_ path: String) -> String {
    var path = path

    for _ in 0..<linkLimit {
      var status = stat()

      guard lstat(path, &status) == 0, status.st_mode & S_IFMT == S_IFLNK,
        let text = linkText(path)
      else { break }

      path = PathNames.isAbsolute(text) ? text : split(path).folder + text
    }

    return path
  }

  /// `path` with its folder's links resolved by the file system, and its last name as given. It asks
  /// the file system, which may never answer.
  ///
  /// The last name is never asked for, since a file being swapped can be reported under the staged
  /// file's name. So it keeps the letter case it was given.
  public static func inResolvedFolder(_ path: String) -> URL {
    let path = path as NSString
    var folder = path.deletingLastPathComponent

    // Foundation may drop a `..` as text, so the file system resolves the folder first. Foundation
    // then spells the result as it spells other paths, such as without a leading `/private`.
    if let real = realpath(folder, nil) {
      defer { free(real) }

      folder =
        URL(fileURLWithPath: String(cString: real), isDirectory: true)
        .resolvingSymlinksInPath().path
    }

    return URL(fileURLWithPath: folder, isDirectory: true)
      .appendingPathComponent(path.lastPathComponent, isDirectory: false)
  }

  /// A path cut before its last name. The folder keeps its slash.
  static func split(_ path: String) -> (folder: String, name: String) {
    var bytes = path.utf8[...]

    while bytes.count > 1, bytes.last == UInt8(ascii: "/") { bytes.removeLast() }

    let name = PathNames.keepingEmpty(bytes).last ?? bytes
    let folder = bytes.dropLast(name.count)

    return (
      folder.isEmpty ? "./" : String(decoding: folder, as: UTF8.self),
      String(decoding: name, as: UTF8.self)
    )
  }

  private static func linkText(_ path: String) -> String? {
    var bytes = [UInt8](repeating: 0, count: Int(PATH_MAX))
    let count = bytes.withUnsafeMutableBytes { readlink(path, $0.baseAddress, $0.count) }

    return count > 0 ? String(decoding: bytes.prefix(count), as: UTF8.self) : nil
  }
}
