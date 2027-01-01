import AAMCore
import Darwin
import Foundation
import Synchronization

/// Reuses a look. No process arguments, Markers or login history are requested.
public enum SystemStartup {
  public static func timeline(in snapshot: Snapshot) -> StartupTimeline {
    StartupTimeline(
      boot: SystemMachineSource.time(of: "kern.boottime"),
      // The console record may have appeared since the most recent look.
      consoleLogin: ConsoleLogin.current(at: .now),
      userID: getuid(), processes: snapshot.processes)
  }
}

enum ConsoleLogin {
  /// Darwin shares the utmpx cursor across calls. Keep the whole traversal together.
  private static let cursor = Mutex<Void>(())

  static func current(at now: Date) -> Date? {
    let account = NSUserName()
    return cursor.withLock { _ in
      setutxent()
      defer { endutxent() }
      return time(account: account, now: now, next: { getutxent()?.pointee })
    }
  }

  static func time(account: String, now: Date, next: () -> utmpx?) -> Date? {
    guard !account.isEmpty else { return nil }
    var result: Date?
    while let entry = next() {
      guard entry.ut_type == USER_PROCESS,
        matches(entry.ut_line, "console"), matches(entry.ut_user, account)
      else { continue }
      let stamp = entry.ut_tv
      guard result == nil, stamp.tv_sec > 0, (0..<1_000_000).contains(stamp.tv_usec)
      else { return nil }
      let date = Date(
        timeIntervalSince1970: Double(stamp.tv_sec) + Double(stamp.tv_usec) / 1_000_000)
      guard date <= now else { return nil }
      result = date
    }
    return result
  }

  private static func matches<Field: BitwiseCopyable>(_ field: Field, _ text: String) -> Bool {
    withUnsafeBytes(of: field) { bytes in
      bytes.prefix { $0 != 0 }.elementsEqual(text.utf8)
    }
  }
}
