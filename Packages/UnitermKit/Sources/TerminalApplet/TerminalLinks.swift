import BrowserModel
import Foundation
import PathNames

/// Why a click on a path opened nothing. The text goes to the pane's status bar.
enum TerminalLinkRefusal: Equatable {
  /// The path is relative, or starts with `~`. It could name another file than the one that was
  /// printed, since the output may come from another host or from before a `cd`.
  case relative

  /// The link, or the path it encodes, is not valid UTF-8, so no text stands for it.
  case notUTF8

  /// A `file:` link that names a host other than this one.
  case otherHost

  /// Text that is not a plain local path, such as control characters or a query on a file link.
  case notPlain

  /// A path that holds U+FFFD. The terminal draws that character in place of a byte that is not
  /// text, so the path may name another file than the one that was printed.
  case replacedCharacter

  /// A web address with a user name, or with characters the overlay could not show as they are.
  case notPlainAddress

  /// The pane holds output that a remote client may have written.
  case remoteOutput

  /// The link text changed between the hover and the click.
  case changed

  /// An earlier click in this tab is still being checked.
  case stillChecking

  var message: String {
    switch self {
    case .relative:
      return
        "Not opened: a relative path may not name the file that printed it. Use an absolute path."

    case .notUTF8:
      return "Not opened: that link is not valid UTF-8."

    case .otherHost:
      return "Not opened: that link names another host."

    case .notPlain:
      return "Not opened: that link is not a plain local path."

    case .replacedCharacter:
      return
        "Not opened: U+FFFD in that path may stand for a byte that is not text."

    case .notPlainAddress:
      return "Not opened: that web address holds a user name or characters that cannot be shown."

    case .remoteOutput:
      return "Not opened: this output may be from another host."

    case .changed:
      return "Not opened: the link changed after it was shown."

    case .stillChecking:
      return "Not opened: a previous click is still being checked."
    }
  }
}

/// What a link's text names. A program chose the text, so nothing here touches the file system.
///
/// The terminal's scheme filter: a click opens an `http` or `https` address as a web link, and a
/// `file:` link or an absolute path as a file. Every other scheme, such as `mailto`, `ssh`, or an
/// app's own, opens nothing and says nothing, since a program printed it and it would start another
/// app. The filter is the same on local and remote output. Remote output then refuses files.
enum TerminalLinkTarget: Equatable {
  /// An absolute local path, as it would open. A `file:` link is shown as its decoded path.
  case file(String)

  /// An `http` or `https` address, as the window will receive it.
  case web(URL)

  /// A path or an address that a click refuses.
  case refused(TerminalLinkRefusal)

  /// Another scheme. A click on it does nothing.
  case notAFile

  static func classify(_ text: String) -> TerminalLinkTarget {
    guard !text.isEmpty else { return .notAFile }

    if let scheme = scheme(of: text) {
      switch scheme.lowercased() {
      case "file": return fileLink(text)
      case "http", "https": return webLink(text)
      default: return .notAFile
      }
    }

    guard PathNames.isAbsolute(text) else { return .refused(.relative) }

    return plain(text)
  }

  /// A web address opens when the overlay can show it as it is. A user name before the host is
  /// refused, since a middle-cut overlay could hide which host follows it. Foundation may encode
  /// the text, so the address the window receives is what the overlay shows.
  private static func webLink(_ text: String) -> TerminalLinkTarget {
    guard isShowable(text), !LocalHostClassifier.carriesCredentials(text),
      let url = URL(string: text)
    else { return .refused(.notPlainAddress) }

    let components = URLComponents(url: url, resolvingAgainstBaseURL: false)

    guard components?.user == nil, components?.password == nil else {
      return .refused(.notPlainAddress)
    }

    return .web(url)
  }

  private static func scheme(of text: String) -> String? {
    guard let colon = text.firstIndex(of: ":") else { return nil }

    let candidate = text[..<colon]

    guard let first = candidate.unicodeScalars.first, first.isASCII, first.properties.isAlphabetic
    else { return nil }

    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-.")

    guard candidate.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

    return String(candidate)
  }

  /// A `file:` link opens only when its host is empty or `localhost`. The path is decoded, and a
  /// query, a fragment, or credentials make the link something other than a path. So does an escaped
  /// slash: no name holds one, and decoding it would name a file inside a folder.
  private static func fileLink(_ text: String) -> TerminalLinkTarget {
    guard let components = URLComponents(string: text), components.query == nil,
      components.fragment == nil, components.user == nil, components.password == nil,
      components.port == nil
    else { return .refused(.notPlain) }

    // Escapes that decode to bytes that are not text leave `host` nil and `path` empty, so both are
    // judged as they are written.
    guard (components.percentEncodedHost ?? "").removingPercentEncoding != nil,
      components.percentEncodedPath.removingPercentEncoding != nil
    else { return .refused(.notUTF8) }

    guard components.percentEncodedPath.range(of: "%2F", options: .caseInsensitive) == nil else {
      return .refused(.notPlain)
    }

    let host = components.host ?? ""

    guard host.isEmpty || host.lowercased() == "localhost" else { return .refused(.otherHost) }

    let path = components.path

    guard PathNames.isAbsolute(path) else { return .refused(.relative) }

    return plain(path)
  }

  /// The overlay shows the path as it is, so a path that would show as something else is refused.
  /// Control and format characters can hide or reorder text, and line and paragraph separators
  /// can break the line. The one exception is a joiner or a tag character inside an emoji, which is
  /// part of how a real name is spelled. It holds for a printed path and for a file link.
  ///
  /// A path with U+FFFD is refused too. The terminal draws it for a byte that is not text, and the
  /// click cannot tell that from a name that really holds it.
  private static func plain(_ path: String) -> TerminalLinkTarget {
    guard isShowable(path, allowing: emojiFormatScalars(in: Array(path.unicodeScalars))) else {
      return .refused(.notPlain)
    }

    guard !path.unicodeScalars.contains("\u{FFFD}") else { return .refused(.replacedCharacter) }

    return .file(path)
  }

  /// Whether every scalar shows as itself. The scalars at the `allowed` offsets are not judged.
  private static func isShowable(_ text: String, allowing allowed: Set<Int> = []) -> Bool {
    text.unicodeScalars.enumerated().allSatisfy { offset, scalar in
      switch scalar.properties.generalCategory {
      case .control, .format, .lineSeparator, .paragraphSeparator, .unassigned, .surrogate:
        return allowed.contains(offset)

      default:
        return true
      }
    }
  }

  /// The offsets of the joiners and tag characters that sit in a well-formed emoji sequence: a zero
  /// width joiner between two emoji, and the tags of a flag that draws as its own.
  private static func emojiFormatScalars(in scalars: [Unicode.Scalar]) -> Set<Int> {
    var offsets: Set<Int> = []

    for index in scalars.indices {
      guard var end = emojiEnd(in: scalars, at: index) else { continue }

      if let flagEnd = flagTagsEnd(in: scalars, at: index) {
        offsets.formUnion((index + 1)..<flagEnd)
        end = flagEnd
      }

      if end < scalars.count, scalars[end] == "\u{200D}", emojiEnd(in: scalars, at: end + 1) != nil
      {
        offsets.insert(end)
      }
    }

    return offsets
  }

  /// Where the emoji at `start` ends, with its presentation selector or skin tone, or nil when no
  /// emoji starts there. ASCII digits and signs count as emoji to Unicode, and not here.
  private static func emojiEnd(in scalars: [Unicode.Scalar], at start: Int) -> Int? {
    guard start < scalars.count else { return nil }

    let base = scalars[start]

    guard !base.isASCII, base.properties.isEmoji, !base.properties.isEmojiModifier else {
      return nil
    }

    let next = start + 1

    guard next < scalars.count else { return next }

    if scalars[next] == "\u{FE0F}" { return next + 1 }

    if base.properties.isEmojiModifierBase, scalars[next].properties.isEmojiModifier {
      return next + 1
    }

    return next
  }

  /// Where the tags of a flag that starts at `start` end, or nil when the text would not show them.
  /// A flag with no drawing of its own shows as the plain black flag, so its letters are hidden.
  /// `ShownName` holds the flags that draw, for saved names and clicks alike.
  private static func flagTagsEnd(in scalars: [Unicode.Scalar], at start: Int) -> Int? {
    guard scalars[start] == "\u{1F3F4}",
      let close = scalars[start...].firstIndex(of: "\u{E007F}")
    else { return nil }

    let tags: ClosedRange<Unicode.Scalar> = "\u{E0020}"..."\u{E007E}"
    let sequence = scalars[start...close]

    guard scalars[(start + 1)..<close].allSatisfy(tags.contains),
      ShownName.scalars(of: String(String.UnicodeScalarView(sequence))).elementsEqual(sequence)
    else { return nil }

    return close + 1
  }

}
