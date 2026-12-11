import Foundation

/// Which shell a terminal tab runs. uniterm picks it once, for a new tab and for a restored tab
/// alike, and hands it to libghostty as the tab's command. So the two cannot run different shells,
/// and the pick is not hidden in the library.
///
/// The rule is libghostty's own, from `Config.finalize` and `launchedFromDesktop` at the pinned
/// commit. A uniterm started from the desktop runs the passwd entry's shell. A uniterm started
/// from a terminal runs `SHELL`. libghostty runs a named shell exactly as it runs its own pick,
/// through `login` and with shell integration chosen by the shell's name.
///
/// One difference is deliberate. libghostty takes an empty `SHELL` as the command, which starts
/// nothing. An empty `SHELL` counts as unset here.
enum ShellPick {
  /// The shell with no passwd entry and no `SHELL`, as libghostty falls back.
  static let fallback = "/bin/sh"

  /// - Parameters:
  ///   - environment: The process environment after the startup scrub, which is what libghostty
  ///     reads.
  ///   - parentIsInit: Whether the parent process is launchd. Finder, the Dock, and `open` start an
  ///     app that way.
  ///   - passwdShell: The shell of the user's passwd entry.
  static func path(environment: [String: String], parentIsInit: Bool, passwdShell: String?)
    -> String
  {
    let fromDesktop = parentIsInit || environment["GHOSTTY_MAC_LAUNCH_SOURCE"] == "app"
    let fromTerminal = !fromDesktop && !(environment["TERM_PROGRAM"] ?? "").isEmpty

    if fromTerminal, let shell = environment["SHELL"], !shell.isEmpty { return shell }

    if let entry = passwdShell, !entry.isEmpty { return entry }

    return fallback
  }

  /// The pick for this process. The engine reads it once as it starts, since the parent can change
  /// later, when the terminal that started uniterm closes.
  static func forThisProcess() -> String {
    var passwdShell: String?

    if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
      passwdShell = String(cString: shell)
    }

    return path(
      environment: ProcessInfo.processInfo.environment, parentIsInit: getppid() == 1,
      passwdShell: passwdShell)
  }

  /// The command libghostty runs for `path`, or nil when the path cannot be quoted safely.
  /// libghostty runs it inside `bash -c "exec -l …"`, so the path must hold nothing that bash
  /// expands in quotes. With nil, libghostty picks by its own rule.
  static func command(path: String) -> String? {
    guard !path.contains(where: { "\"\\$`".contains($0) }) else { return nil }

    return "\"\(path)\""
  }
}
