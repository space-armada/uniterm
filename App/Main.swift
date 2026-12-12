import AppKit
import TerminalSurface

@main
enum UnitermMain {
  @MainActor
  static func main() {
    // libghostty starts before any AppKit object exists.
    let terminalStart: TerminalEngineStart
    do {
      terminalStart = try TerminalEngineStart.start(
        resourcesDirectory: AppDelegate.ghosttyResourcesDirectory())
    } catch {
      fatalError("libghostty started before main: \(error)")
    }

    let debugEnvironment = InheritedEnvironment.debugVariables(in: terminalStart.environment)

    #if DEBUG
      RecordingApplication.startIfAsked(by: debugEnvironment)
    #endif

    let application = UnitermApplication.shared
    let delegate = AppDelegate(debugEnvironment: debugEnvironment, terminalStart: terminalStart)
    application.delegate = delegate
    (application as? UnitermApplication)?.holdsQuit = { [weak delegate] in
      delegate?.isHoldingQuit == true
    }

    #if DEBUG
      (application as? UnitermApplication)?.droppedQuit = {
        LayoutReadHoldTestHook.noteDroppedQuit(environment: debugEnvironment)
      }
    #endif

    application.setActivationPolicy(.regular)
    application.run()
  }
}
