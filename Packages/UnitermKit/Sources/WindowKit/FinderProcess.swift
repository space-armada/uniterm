import Foundation

/// What came of asking Finder to show a file.
public enum FinderReveal: Sendable, Equatable {
  case shown

  /// Finder did not show it. The text is what the system said, and may be empty.
  case failed(String)
}

/// Shows a file in Finder. A cancel of the task ends the attempt.
public typealias FinderRevealer = @Sendable (URL) async -> FinderReveal

/// Shows a file in Finder by running `/usr/bin/open -R`.
///
/// AppKit's own reveal reads the file on the thread that calls it. A drive that stopped answering
/// holds that thread, and nothing takes it back. A process can be ended, and uniterm itself then
/// makes no call on the file.
public enum FinderProcess {
  public static func revealer(
    running executable: URL = URL(fileURLWithPath: "/usr/bin/open", isDirectory: false)
  ) -> FinderRevealer {
    { file in await reveal(file, running: executable) }
  }

  private static func reveal(_ file: URL, running executable: URL) async -> FinderReveal {
    guard !Task.isCancelled else { return .shown }

    nonisolated(unsafe) let process = Process()
    let errors = Pipe()
    process.executableURL = executable

    // The path is one argument and passes through no shell. `--` ends the options, so no name is
    // read as one.
    process.arguments = ["-R", "--", file.path]

    // A working directory on a dead drive would hold the new process before it ran.
    process.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = errors

    let (ends, end) = AsyncStream.makeStream(of: FinderReveal.self)
    process.terminationHandler = { ended in
      guard ended.terminationStatus != 0 else {
        end.yield(.shown)
        return
      }

      let said = (try? errors.fileHandleForReading.readToEnd()).flatMap { $0 }
      let text = String(decoding: said ?? Data(), as: UTF8.self)
      end.yield(.failed(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    do {
      try process.run()
    } catch {
      return .failed(error.localizedDescription)
    }

    // A cancelled task leaves the loop at once, even when the process is held in a call that no
    // signal interrupts. The signal is one no process can catch or ignore, so a held process ends as
    // its call returns and asks nothing more of Finder. Foundation then reaps it.
    return await withTaskCancellationHandler {
      for await result in ends { return result }

      return .shown
    } onCancel: {
      if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
  }
}
