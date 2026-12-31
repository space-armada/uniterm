import Darwin
import LookupPool
import LookupWire
import SourceAccess

/// Looks up which drive holds a driver's package or interpreter through the lookup helpers, so a
/// drive that stopped answering holds no thread of the app's.
public enum HelperDriverPathLooker {
  public static func looking(over pool: LookupPool) -> DriverPathLooking {
    { path in
      guard let asked = LookupPath(path) else { return .absent }

      // The user's own Run or Restart asks, so it waits out no pause between helper restarts.
      let answer = await pool.answer(
        .info(asked, followsLink: true), for: .noPane, skippingRestartWait: true)

      switch answer {
      case .yes(.info(let info, _)):
        return .found(FileIdentity(device: info.device, inode: info.inode))

      case .no(.posix(ENOENT)), .no(.posix(ENOTDIR)), .no(.posix(ELOOP)):
        return .absent

      case .no(.posix(EACCES)), .no(.posix(EPERM)):
        return .unchecked("A folder on its path may not be searched.")

      case .unchecked(let reason):
        return .unchecked(reason.message)

      case .yes, .no:
        return .unchecked(LookupUnchecked.failed(EPROTO).message)
      }
    }
  }
}
