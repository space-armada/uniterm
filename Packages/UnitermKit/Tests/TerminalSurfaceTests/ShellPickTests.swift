import XCTest

@testable import TerminalSurface

final class ShellPickTests: XCTestCase {
  private let terminal = ["SHELL": "/bin/bash", "TERM_PROGRAM": "WezTerm"]

  /// Catches a pick that ignores `SHELL` in a uniterm started from a terminal. A restored tab then
  /// runs the login shell while a new tab runs `SHELL`. The expected values follow libghostty's
  /// rule at the pinned commit, read from its source.
  func testAUnitermStartedFromATerminalRunsItsShellVariable() {
    XCTAssertEqual(
      ShellPick.path(environment: terminal, parentIsInit: false, passwdShell: "/bin/zsh"),
      "/bin/bash")
  }

  /// Catches a pick that follows `SHELL` in a uniterm started from the desktop, where the
  /// variable holds whatever the login session had. Each sign of a desktop start is tried alone:
  /// a launchd parent, the launch-source mark, and no `TERM_PROGRAM`.
  func testAUnitermStartedFromTheDesktopRunsThePasswdShell() {
    XCTAssertEqual(
      ShellPick.path(environment: terminal, parentIsInit: true, passwdShell: "/bin/zsh"),
      "/bin/zsh")

    var marked = terminal
    marked["GHOSTTY_MAC_LAUNCH_SOURCE"] = "app"

    XCTAssertEqual(
      ShellPick.path(environment: marked, parentIsInit: false, passwdShell: "/bin/zsh"), "/bin/zsh")
    XCTAssertEqual(
      ShellPick.path(
        environment: ["SHELL": "/bin/bash"], parentIsInit: false, passwdShell: "/bin/zsh"),
      "/bin/zsh")
    XCTAssertEqual(
      ShellPick.path(
        environment: ["SHELL": "/bin/bash", "TERM_PROGRAM": ""], parentIsInit: false,
        passwdShell: "/bin/zsh"),
      "/bin/zsh")
  }

  /// Catches a pick with nothing to run. A terminal start with no `SHELL`, or an empty one, falls
  /// to the passwd shell. With no passwd shell either, the pick is `/bin/sh`.
  func testAMissingSourceFallsToTheNextOne() {
    let bare = ["TERM_PROGRAM": "WezTerm"]

    XCTAssertEqual(
      ShellPick.path(environment: bare, parentIsInit: false, passwdShell: "/bin/zsh"), "/bin/zsh")
    XCTAssertEqual(
      ShellPick.path(
        environment: ["TERM_PROGRAM": "WezTerm", "SHELL": ""], parentIsInit: false,
        passwdShell: "/bin/zsh"),
      "/bin/zsh")
    XCTAssertEqual(
      ShellPick.path(environment: bare, parentIsInit: false, passwdShell: nil), "/bin/sh")
    XCTAssertEqual(
      ShellPick.path(environment: terminal, parentIsInit: true, passwdShell: nil), "/bin/sh")
  }

  /// Catches a command that bash would expand, and a path that loses its quotes. libghostty runs
  /// the command inside a double-quoted `bash -c` string.
  func testTheCommandQuotesThePathOrRefusesIt() {
    XCTAssertEqual(ShellPick.command(path: "/bin/zsh"), "\"/bin/zsh\"")
    XCTAssertEqual(ShellPick.command(path: "/opt/my shells/fish"), "\"/opt/my shells/fish\"")
    XCTAssertNil(ShellPick.command(path: "/tmp/$(id)/zsh"))
    XCTAssertNil(ShellPick.command(path: "/tmp/a\"b"))
    XCTAssertNil(ShellPick.command(path: "/tmp/a`b"))
    XCTAssertNil(ShellPick.command(path: "/tmp/a\\b"))
  }
}
