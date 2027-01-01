import AppletKit
import BrowserModel
import Foundation

/// What the look for a download to show in Finder found.
public enum RevealLook: Sendable, Equatable {
  case there
  case missing

  /// The file could not be checked. The text is a sentence that says why.
  case unchecked(String)
}

/// Looks for a download without a thread of the app waiting in it. The flag is set when the user
/// asks again.
public typealias RevealLooker = @Sendable (_ file: URL, _ again: Bool) async -> RevealLook

extension RoutedOpener {
  /// Shows a download in Finder once it is found, with the banner of `controller` for the wait.
  ///
  /// A look that takes longer than the patience has a row with Cancel. A file found after that
  /// takes Finder to the front only when the user has not moved on and uniterm is still the active
  /// app. Otherwise the banner offers it behind a button. The same holds while Finder is still
  /// being asked, and the attempt is then ended. `outcome` carries the sentence for a file that is
  /// gone, or that Finder could not show.
  func revealDownload(
    _ file: URL, in controller: MainWindowController, outcome: (any AppletOutcomeRoute)?,
    again: Bool = false
  ) {
    let waits = controller.openWaits
    let asked = context(for: nil, request: OpenRequest(isBatch: false))
    var work: Task<Void, Never>?

    guard let id = waits.beginReveal(file, cancel: { work?.cancel() }) else { return }

    // A press on Try Again or Show in Finder asks for the whole reveal once more.
    let askAgain: @MainActor () -> Void = { [weak self, weak controller] in
      guard let self, let controller else { return }

      revealDownload(file, in: controller, outcome: outcome, again: true)
    }

    let patience = patience
    let look = lookForReveal
    let show = showInFinder
    let drive = { [reads] in reads.driveName(of: file.path) }
    let mayComeForward = { [weak self] in
      guard let self else { return false }

      return isAppActive() && isUntouched(asked)
    }

    let tick = revealTick

    // Nil when the user moved on while Finder was still being asked, which ends the attempt.
    let showUnlessMovedOn: @MainActor (UInt64) async -> FinderReveal? = { id in
      let showing = Task { await show(file) }
      let watch = Task { @MainActor in
        var wasAway = false

        while true {
          await tick()

          guard !Task.isCancelled else { return false }

          // Finder comes forward a moment before a reveal that worked ends, and uniterm is then no
          // longer the active app. Only a reveal still running a whole tick later is ended.
          let isAway = waits.isRevealShown(id) && !mayComeForward()

          if isAway && wasAway {
            showing.cancel()

            return true
          }

          wasAway = isAway
        }
      }
      let result = await withTaskCancellationHandler {
        await showing.value
      } onCancel: {
        showing.cancel()
      }

      watch.cancel()

      return await watch.value ? nil : result
    }

    // Holds the file behind a button, for a user who moved on.
    let offer: @MainActor (UInt64) -> Void = { id in
      waits.finishReveal(id)
      waits.offerReveal(file, show: askAgain)
    }

    work = Task { @MainActor in
      let late = Task { @MainActor in
        await patience()

        if !Task.isCancelled { waits.showReveal(id, drive: drive()) }
      }
      defer {
        late.cancel()
        waits.finishReveal(id)
      }

      let found = await look(file, again)

      guard !Task.isCancelled else { return }

      let name = file.lastPathComponent

      switch found {
      case .missing:
        outcome?.deliver(AppletNotice(.warning, DownloadMessage.moved(name)))

      case .unchecked(let reason):
        waits.finishReveal(id)
        waits.failReveal(file, reason: reason, retry: askAgain)

      case .there:
        guard !waits.isRevealShown(id) || mayComeForward() else { return offer(id) }

        let shown = await showUnlessMovedOn(id)

        guard !Task.isCancelled else { return }
        guard let shown else { return offer(id) }
        guard case .failed(let reason) = shown else { return }

        outcome?.deliver(AppletNotice(.warning, DownloadMessage.notShown(name, reason: reason)))
      }
    }
  }
}
