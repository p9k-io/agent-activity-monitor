import Foundation

/// The Cleanups that are over while something they have asked to exit still runs.
///
/// An application can have a question for the person, and a program can need longer than the app
/// waits for it. What exits after all is written down and told as well.
public struct FollowedCleanups: Sendable {
  /// Those of which more has exited since the look before.
  public struct News: Sendable, Equatable {
    /// What a person has confirmed, by the identifier of its dialog.
    public fileprivate(set) var confirmed: [CleanupFlow.ID: CleanupReport] = [:]
    /// What the rules have decided.
    public fileprivate(set) var ordered: [CleanupOrderReport] = []

    public init() {}
  }

  /// For how long after a Cleanup it counts for that when something exits. Later nobody can tell any
  /// more whether it was because of that.
  fileprivate static let span: TimeInterval = 600

  private var confirmed: [CleanupFlow.ID: CleanupReport] = [:]
  /// By when they were over. The rules never give two orders at once.
  private var ordered: [Date: CleanupOrderReport] = [:]

  public init() {}

  /// Follows a Cleanup a person has confirmed, from the moment it is over. What it has asked counts
  /// for no earlier one from then on.
  ///
  /// - Parameter id: That of its dialog.
  public mutating func add(_ report: CleanupReport, id: CleanupFlow.ID) {
    leave(report.exits.asked)
    confirmed[id] = report
  }

  /// The same for one the rules have decided.
  public mutating func add(_ report: CleanupOrderReport) {
    leave(report.exits.asked)
    ordered[report.endedAt] = report
  }

  private mutating func leave(_ processes: Set<ProcessRecord.Key>) {
    for id in confirmed.keys { confirmed[id]?.exits.leave(processes) }
    for date in ordered.keys { ordered[date]?.exits.leave(processes) }
  }

  /// Knows from now on how much memory was in use when a Cleanup was over.
  public mutating func remember(usedAfter: UInt64?, of id: CleanupFlow.ID) {
    confirmed[id]?.usedAfter = usedAfter
  }

  /// Goes by what runs now, and lets go of whatever nobody has to follow any more.
  ///
  /// - Parameter others: What a person is ending right now. It counts for their Cleanup, unless
  ///   nothing comes of that.
  public mutating func follow(
    _ snapshot: Snapshot, besides others: Set<ProcessRecord.Key> = []
  ) -> News {
    var news = News()
    news.confirmed = confirmed.follow(snapshot, besides: others)
    news.ordered = Array(ordered.follow(snapshot, besides: others).values)
    return news
  }
}

extension Dictionary where Value: FinishedCleanup {
  /// - Returns: Those of which more has exited.
  fileprivate mutating func follow(
    _ snapshot: Snapshot, besides others: Set<ProcessRecord.Key>
  ) -> Self {
    // Whoever has set the clock back has made it impossible to tell how long ago it was.
    self = filter { _, report in
      !report.exits.isOver
        && (0...FollowedCleanups.span).contains(snapshot.takenAt.timeIntervalSince(report.endedAt))
    }
    var news: Self = [:]
    for (id, var report) in self where report.follow(snapshot, besides: others) {
      self[id] = report
      news[id] = report
    }
    return news
  }
}
