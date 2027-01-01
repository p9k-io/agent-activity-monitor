import Foundation

/// Follows from one reading to the next which background items have failed.
///
/// launchd tells how the last run ended and nothing about those before. An item that is between two
/// tries looks the same as one that has given up, and one that has run well for weeks after a crash
/// the same as one that crashes every minute. So one reading is not enough to tell.
public struct FailureWatch: Sendable {
  /// How far apart two readings have to be, in seconds. launchd is asked again at once when
  /// something new runs, and two readings right after each other are worth no more than one.
  private static let distance: TimeInterval = 30
  /// How long an item has to run until the failed run before does not count any more, in seconds.
  private static let probation: TimeInterval = 10 * 60

  /// What readings in a row have told that all found the last run of an item failed.
  private struct Row {
    /// When the first one was.
    var since: Date
    /// What the item ran as at the latest one.
    var pids: Set<Int32>
    /// When the latest one was at which such a run was over, far enough from the first one.
    var endedAt: Date?
  }

  private var rows: [LaunchItem.ID: Row] = [:]

  public init() {}

  /// Takes in a reading.
  ///
  /// - Returns: The items that do not run and had failed at another reading that is far enough away,
  ///   and those that run again after one more run has failed.
  public mutating func failing(in launch: LaunchState) -> Set<LaunchItem.ID> {
    let now = launch.readAt
    let before = rows
    rows = [:]
    var failing: Set<LaunchItem.ID> = []
    for (id, failure) in launch.failures {
      var row = before[id] ?? Row(since: now, pids: failure.pids)
      // A clock that was set back must not put anything in the future.
      row.since = min(row.since, now)
      row.endedAt = row.endedAt.map { min($0, now) }
      let isFarEnough = now.timeIntervalSince(row.since) >= Self.distance
      if isFarEnough, !row.pids.isSubset(of: failure.pids) { row.endedAt = now }
      row.pids = failure.pids
      rows[id] = row

      let isOnProbation = row.endedAt.map { now.timeIntervalSince($0) < Self.probation } ?? false
      if failure.pids.isEmpty ? isFarEnough : isOnProbation { failing.insert(id) }
    }
    return failing
  }
}

extension LaunchState {
  /// A last run that has ended with an error.
  struct Failure {
    /// How it ended, the way `Domain.lastExit` has it.
    let exit: Int32
    /// What the item runs as by now. Empty when it does not run.
    let pids: Set<Int32>
  }

  /// Signals that end a program because of a mistake in it. With any other one somebody has ended
  /// it, or macOS has.
  private static let crashes: Set<Int32> = [
    SIGILL, SIGTRAP, SIGABRT, SIGEMT, SIGFPE, SIGBUS, SIGSEGV, SIGSYS,
  ]

  /// Every item that somebody has added and whose last run has failed. That can be weeks ago when it
  /// has run ever since.
  var failures: [LaunchItem.ID: Failure] {
    var failures: [LaunchItem.ID: Failure] = [:]
    for domain in domains {
      for (label, exit) in domain.lastExit where exit > 0 || Self.crashes.contains(-exit) {
        guard let item = domain.items[label], !item.isApple else { continue }
        failures[item.id] = Failure(
          exit: exit, pids: Set(domain.labelByPID.filter { $0.value == label }.keys))
      }
    }
    return failures
  }
}
