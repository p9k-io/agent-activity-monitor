import Foundation

/// Follows from one reading to the next which background items have failed.
///
/// launchd tells how the last run ended and nothing about those before. An item that is between two
/// tries looks the same as one that has given up, so one reading is not enough to tell.
public struct FailureWatch: Sendable {
  /// How far apart two readings have to be, in seconds. launchd is asked again at once when
  /// something new runs, and two readings right after each other are worth no more than one.
  private static let distance: TimeInterval = 30

  /// Since when every reading has found an item failed.
  private var since: [LaunchItem.ID: Date] = [:]

  public init() {}

  /// Takes in a reading.
  ///
  /// - Returns: The items that had failed at this one and at all others back to one that is far
  ///   enough away.
  public mutating func failing(in launch: LaunchState) -> Set<LaunchItem.ID> {
    let before = since
    since = launch.failures.keys.reduce(into: [:]) { since, id in
      // A clock that was set back must not put the first reading in the future.
      since[id] = min(before[id] ?? launch.readAt, launch.readAt)
    }
    return Set(since.filter { launch.readAt.timeIntervalSince($0.value) >= Self.distance }.keys)
  }
}

extension LaunchState {
  /// Signals that end a program because of a mistake in it. With any other one somebody has ended
  /// it, or macOS has.
  private static let crashes: Set<Int32> = [
    SIGILL, SIGTRAP, SIGABRT, SIGEMT, SIGFPE, SIGBUS, SIGSEGV, SIGSYS,
  ]

  /// How the last run ended of every item that has failed, does not run right now and is started
  /// again.
  var failures: [LaunchItem.ID: Int32] {
    var failures: [LaunchItem.ID: Int32] = [:]
    for domain in domains {
      lazy var running = Set(domain.labelByPID.values)
      for (label, exit) in domain.lastExit where exit > 0 || Self.crashes.contains(-exit) {
        guard let item = domain.items[label], item.isScheduled || item.restart != .never,
          !running.contains(label)
        else { continue }
        failures[item.id] = exit
      }
    }
    return failures
  }
}
