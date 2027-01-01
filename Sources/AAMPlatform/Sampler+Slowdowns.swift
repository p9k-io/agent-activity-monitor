import AAMCore
import Foundation

/// How the looks follow what a person has slowed down. The app slows down and gives back what they
/// name: nothing here changes how fast a process runs.
extension Sampler {
  /// Finds out who is slow and who has to get their full speed back, and writes down what has
  /// changed about it.
  func followSlowdowns(in reading: Reading) -> SlowdownWatch.Judgement {
    // Nothing can be slowed down without one.
    guard let store else { return SlowdownWatch.Judgement() }
    let judgement = slowdowns.judge(
      try? store.slowdowns(), at: reading, launch: launch,
      planner: CleanupPlanner(ownUser: ownUser, protectingAppIn: reading.tree),
      catalog: builder.catalog)
    // What could not be written down the next look says again.
    try? store.follow(judgement.changes)
    return judgement
  }

  /// Ends every slowdown one of these is a member of. The next look names who has to get their full
  /// speed back.
  public func endSlowdowns(of processes: [ProcessRecord.Key]) { slowdowns.end(processes) }

  /// Ends everything that is slowed down, because the app is about to quit. Whatever is slowed down
  /// after that ends at once.
  public func endAllSlowdowns() { slowdowns.endAll() }

  /// Whether a slowdown has come to its end, and somebody may still be slow because of it. The next
  /// look is worth taking soon then, and the app should not quit yet.
  public var isEndingSlowdown: Bool { slowdowns.isEnding }

  /// - Parameters:
  ///   - processes: Those of `Sample.fullSpeed` who have it back. The others are named again.
  ///   - awake: How long the Mac has been awake by now.
  public func didGiveFullSpeed(
    to processes: [ProcessRecord.Key],
    at awake: Duration = .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)))
  ) {
    slowdowns.didGiveFullSpeed(to: processes, at: awake)
  }
}

extension Store {
  /// Who is slow, for somebody who looks once. Nothing is written down.
  func slowed(
    in reading: Reading, launch: LaunchState?, ownUser: UInt32
  ) -> Set<ProcessRecord.Key> {
    guard let records = try? slowdowns(), !records.isEmpty else { return [] }
    var watch = SlowdownWatch()
    return watch.judge(
      records, at: reading, launch: launch,
      planner: CleanupPlanner(ownUser: ownUser, protectingAppIn: reading.tree)
    ).slowed
  }
}
