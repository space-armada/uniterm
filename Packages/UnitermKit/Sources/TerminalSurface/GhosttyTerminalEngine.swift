import AppKit
import ChildGuardWire
import Foundation
internal import GhosttyKit
import OSLog
import Theme

public enum TerminalEngineError: Error {
  case initFailed(code: Int32)
  case invalidConfig([String])
  case appCreateFailed
  case surfaceCreateFailed
}

/// Runs libghostty's one-time global setup. It passes a fixed argv, so command-line flags of
/// uniterm never reach libghostty.
///
/// libghostty starts once per process. The first start decides, and every later call returns its
/// result.
///
/// At its start libghostty copies the process environment, and its own code reads only that copy.
/// C libraries it links, such as its crash reporter and gettext, may still read the process.
@MainActor
enum GhosttyGlobal {
  private static var result: Int32?

  /// The start's result, 0 for success. It starts libghostty with no options when nothing has
  /// started it yet.
  static var initResult: Int32 {
    if let result { return result }

    let started = withProgramArguments { ghostty_init(1, $0) }
    result = started
    return started
  }

  /// Starts libghostty with the directory of its resources, which wins over an inherited
  /// `GHOSTTY_RESOURCES_DIR`, and the variables it must never read from the process environment.
  /// Returns the earlier result when libghostty has already started.
  static func start(
    resourcesDirectory: URL?, scrubbedNames: [String], scrubbedPrefixes: [String]
  ) -> Int32 {
    if let result { return result }

    var strings: [UnsafeMutablePointer<CChar>] = []
    defer {
      for string in strings {
        free(string)
      }
    }

    func copy(_ string: String) -> UnsafePointer<CChar> {
      let pointer = strdup(string)!
      strings.append(pointer)
      return UnsafePointer(pointer)
    }

    let resources = resourcesDirectory.map { copy($0.path) }
    let names: [UnsafePointer<CChar>?] = scrubbedNames.map(copy)
    let prefixes: [UnsafePointer<CChar>?] = scrubbedPrefixes.map(copy)

    let started = names.withUnsafeBufferPointer { names in
      prefixes.withUnsafeBufferPointer { prefixes in
        var options = ghostty_init_options_s(
          resources_dir: resources, scrub_names: names.baseAddress, scrub_name_count: names.count,
          scrub_prefixes: prefixes.baseAddress, scrub_prefix_count: prefixes.count)

        return withProgramArguments { ghostty_init_with_options(1, $0, &options) }
      }
    }

    result = started
    return started
  }

  private static func withProgramArguments(
    _ body: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
  ) -> Int32 {
    var program = Array("uniterm".utf8CString)

    return program.withUnsafeMutableBufferPointer { buffer in
      var argv: [UnsafeMutablePointer<CChar>?] = [buffer.baseAddress, nil]
      return argv.withUnsafeMutableBufferPointer { body($0.baseAddress) }
    }
  }
}

/// The libghostty implementation of the terminal engine.
///
/// uniterm builds the libghostty config from its own theme tokens and loads no other file. The
/// config goes in a per-instance file because libghostty reads config only from a file path.
@MainActor
public final class GhosttyTerminalEngine: TerminalEngine {
  private let logger = Logger(subsystem: "dev.uniterm.app", category: "terminal")
  private let store: TerminalConfigStore
  private let pasteboard: NSPasteboard
  private let wakeupTarget = WakeupTarget()
  private var app: ghostty_app_t?
  private var config: ghostty_config_t?
  private var palette: ThemePalette
  private let sessions = NSHashTable<GhosttySurfaceView>.weakObjects()
  private var notificationTokens: [any NSObjectProtocol] = []
  private let helperDirectory: URL
  private let registrar: (any ChildRegistrar)?

  /// True once this instance has written the replay launchers. A later uniterm build may change
  /// them, so each instance writes them once before its first replay.
  private var launchersInstalled = false

  /// The shell every tab runs, new or restored. It is read once, as the engine starts.
  private let shell = ShellPick.forThisProcess()

  /// What each new session's child starts its environment from.
  enum ChildBase {
    /// This process's environment as the session starts. libghostty keeps a copy of the
    /// environment from its own start, so an edit made after that reaches a child only this way.
    case process

    /// libghostty's copy of the environment, taken at its start.
    case libghosttyCopy

    case given([String: String])
  }

  var childBase = ChildBase.process

  /// The search path a shell gets when uniterm itself was started with none.
  static let defaultPath = "/usr/bin:/bin:/usr/sbin:/sbin"

  /// - Parameters:
  ///   - resourcesDirectory: The `ghostty` directory that holds the shell-integration scripts, next
  ///     to the `terminfo` directory. The engine always exports it as `GHOSTTY_RESOURCES_DIR`, so a
  ///     value inherited from another Ghostty never decides which resources the shells use.
  ///   - helperDirectory: The directory that holds uniterm's `ghostty` helper. Ghostty's shell
  ///     integration finds it through `GHOSTTY_BIN_DIR`. See `launchEnvironment`.
  /// `pasteboard` is the clipboard every session copies to, pastes from, and answers programs
  /// with. The app uses the system's.
  ///
  /// `registrar` is told of every session's child, so the child ends if the app dies. Nil leaves
  /// the sessions unguarded.
  public init(
    configStore: TerminalConfigStore, resourcesDirectory: URL, helperDirectory: URL,
    palette: ThemePalette, pasteboard: NSPasteboard = .general,
    registrar: (any ChildRegistrar)? = nil
  ) throws {
    self.pasteboard = pasteboard
    self.registrar = registrar
    self.store = configStore
    self.palette = palette
    self.helperDirectory = helperDirectory

    setenv("GHOSTTY_RESOURCES_DIR", resourcesDirectory.path, 1)

    let initResult = GhosttyGlobal.initResult
    guard initResult == 0 else {
      throw TerminalEngineError.initFailed(code: initResult)
    }

    store.removeStaleFiles()
    let config = try makeConfig(for: palette)
    self.config = config

    wakeupTarget.engine = self

    var runtime = GhosttyCallbacks.runtimeConfig(
      userdata: Unmanaged.passRetained(wakeupTarget).toOpaque())

    guard let app = ghostty_app_new(&runtime, config) else {
      Unmanaged.passUnretained(wakeupTarget).release()
      ghostty_config_free(config)
      self.config = nil
      throw TerminalEngineError.appCreateFailed
    }

    self.app = app
    ghostty_app_set_focus(app, NSApp?.isActive ?? true)
    observeApplication()
  }

  isolated deinit {
    for token in notificationTokens {
      NotificationCenter.default.removeObserver(token)
    }

    if let app {
      ghostty_app_free(app)
      Unmanaged.passUnretained(wakeupTarget).release()
    }

    if let config {
      ghostty_config_free(config)
    }

    store.removeOwnFile()
  }

  /// Deletes this instance's generated config. The app calls it as it quits.
  public func removeConfigFile() {
    store.removeOwnFile()
  }

  public var anySessionRunningSomething: Bool {
    sessions.allObjects.contains { !$0.hasExited && $0.isRunningSomething }
  }

  public func makeSession(launch: TerminalLaunch, clipboardPolicy: TerminalClipboardPolicy) throws
    -> any TerminalSession
  {
    guard let app else { throw TerminalEngineError.appCreateFailed }

    var launch = launch
    launch.environment = Self.launchEnvironment(
      launch.environment, helperDirectory: helperDirectory,
      inheritedPath: ProcessInfo.processInfo.environment["PATH"])

    let replay = launch.program == nil ? launch.replay.flatMap(prepareReplay) : nil

    if let replay {
      launch.environment.merge(replay.environment) { $1 }
    }

    let baseEnvironment: [String: String]? =
      switch childBase {
      case .process: ProcessInfo.processInfo.environment
      case .libghosttyCopy: nil
      case .given(let base): base
      }

    let view: GhosttySurfaceView
    do {
      view = try GhosttySurfaceView(
        app: app, launch: launch, clipboardPolicy: clipboardPolicy, pasteboard: pasteboard,
        shellCommand: replay?.command ?? ShellPick.command(path: shell),
        baseEnvironment: baseEnvironment, registrar: registrar)
    } catch {
      if let file = replay?.file { try? FileManager.default.removeItem(at: file) }
      throw error
    }

    sessions.add(view)
    return view
  }

  /// Where the replay launchers and the files they show live, inside the config directory.
  var replayDirectory: URL {
    store.directory.appending(path: "replay", directoryHint: .isDirectory)
  }

  /// Writes the launch's saved output and picks the launcher that shows it. Nil when the output is
  /// empty or the files cannot be written. The shell then starts without it, since saved output is
  /// never worth a tab that fails to open.
  private func prepareReplay(_ text: String) -> (
    command: String, environment: [String: String], file: URL
  )? {
    guard let text = ScrollbackText.prepared(text) else { return nil }

    let launcher = replayDirectory.appending(path: ScrollbackReplay.launcherName(forShell: shell))

    guard let command = ScrollbackReplay.command(launcher: launcher) else {
      logger.warning("the replay folder's path cannot be quoted, so no output is shown")
      return nil
    }

    do {
      if !launchersInstalled {
        ScrollbackReplay.removeStaleFiles(in: replayDirectory)
        try ScrollbackReplay.installLaunchers(in: replayDirectory)
        launchersInstalled = true
      }

      let file = try ScrollbackReplay.writeReplayFile(text, in: replayDirectory)

      return (
        command,
        [ScrollbackReplay.fileVariable: file.path, ScrollbackReplay.shellVariable: shell],
        file
      )
    } catch {
      logger.error("the saved output was not written: \(String(describing: error))")
      return nil
    }
  }

  /// libghostty points `GHOSTTY_BIN_DIR` at the host executable's directory and appends that
  /// directory to `PATH`, assuming the host is Ghostty itself. uniterm sets both instead, so every
  /// shell sees values uniterm chose. A launch's own value still wins.
  ///
  /// `GHOSTTY_BIN_DIR` names uniterm's helper, which stands in for `ghostty +ssh`. `PATH` is the
  /// one uniterm inherited, without uniterm's own executable directory.
  static func launchEnvironment(
    _ environment: [String: String], helperDirectory: URL, inheritedPath: String?
  ) -> [String: String] {
    let chosen = [
      "GHOSTTY_BIN_DIR": helperDirectory.path,
      "PATH": inheritedPath ?? defaultPath,
    ]

    return chosen.merging(environment) { $1 }
  }

  public func apply(palette: ThemePalette) throws {
    guard let app, palette != self.palette else { return }

    let updated = try makeConfig(for: palette)
    ghostty_app_update_config(app, updated)

    if let previous = config {
      ghostty_config_free(previous)
    }

    config = updated
    self.palette = palette
  }

  func tick() {
    guard let app else { return }

    ghostty_app_tick(app)
  }

  private func makeConfig(for palette: ThemePalette) throws -> ghostty_config_t {
    let file = try store.write(try TerminalConfig.make(palette: palette).render())

    guard let config = ghostty_config_new() else {
      throw TerminalEngineError.appCreateFailed
    }

    ghostty_config_load_file(config, file.path)
    ghostty_config_finalize(config)

    let count = ghostty_config_diagnostics_count(config)
    if count > 0 {
      var messages: [String] = []
      for index in 0..<count {
        if let message = ghostty_config_get_diagnostic(config, index).message {
          messages.append(String(cString: message))
        }
      }

      ghostty_config_free(config)
      throw TerminalEngineError.invalidConfig(messages)
    }

    return config
  }

  private func observeApplication() {
    let center = NotificationCenter.default

    let active = center.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.setApplicationFocus(true) }
    }

    let inactive = center.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.setApplicationFocus(false) }
    }

    let keyboard = center.addObserver(
      forName: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        if let app = self?.app {
          ghostty_app_keyboard_changed(app)
        }
      }
    }

    notificationTokens = [active, inactive, keyboard]
  }

  private func setApplicationFocus(_ focused: Bool) {
    guard let app else { return }

    ghostty_app_set_focus(app, focused)
  }
}
