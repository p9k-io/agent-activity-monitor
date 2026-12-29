import Foundation

/// Who of those a Cleanup has asked to exit has done so by now.
struct CleanupExits: Sendable, Equatable {
  private(set) var exited: Set<ProcessRecord.Key>
  /// Who was asked and still runs.
  private(set) var running: Set<ProcessRecord.Key>
  /// Those of them that another Cleanup has asked since. When they exit it counts for that one.
  private var leftToOthers: Set<ProcessRecord.Key> = []

  init(exited: Set<ProcessRecord.Key>, running: Set<ProcessRecord.Key>) {
    self.exited = exited
    self.running = running
  }

  /// Whether there is nobody left to wait for.
  var isOver: Bool { running.isSubset(of: leftToOthers) }

  /// Everybody it has asked, unless another Cleanup has done so since.
  var asked: Set<ProcessRecord.Key> { exited.union(running).subtracting(leftToOthers) }

  /// - Parameters:
  ///   - still: Everybody who runs now.
  ///   - others: What another Cleanup is ending right now.
  /// - Returns: Whether more of them have exited.
  mutating func follow(
    _ still: Set<ProcessRecord.Key>, besides others: Set<ProcessRecord.Key>
  ) -> Bool {
    let gone = running.subtracting(still).subtracting(leftToOthers).subtracting(others)
    running.subtract(gone)
    exited.formUnion(gone)
    return !gone.isEmpty
  }

  /// Leaves some of them to another Cleanup, which has asked them as well.
  mutating func leave(_ processes: Set<ProcessRecord.Key>) {
    leftToOthers.formUnion(running.intersection(processes))
  }
}

/// What became of a Cleanup that is over, whoever has decided it.
protocol FinishedCleanup {
  /// When it was over.
  var endedAt: Date { get }
  var exits: CleanupExits { get set }
  mutating func follow(_ snapshot: Snapshot, besides others: Set<ProcessRecord.Key>) -> Bool
}

extension Snapshot {
  /// Everybody who still runs. Nil when the system could not list them: that does not mean that
  /// everybody has ended.
  var stillRunning: Set<ProcessRecord.Key>? {
    processes.isEmpty ? nil : Set(processes.lazy.filter { !$0.isZombie }.map(\.key))
  }
}
