import Foundation

/// Processes a person has slowed down together, for as long as they are.
///
/// macOS does not tell whether a process was slowed down, nor by whom. So whoever does it writes
/// it down first, and goes by that when the time has come to undo it.
public struct Slowdown: Sendable, Equatable, Codable, Identifiable {
  /// Said to a person when nothing can be written down.
  public static let needsData =
    "The app cannot open its data, so it could not undo this later."

  /// The process a person has asked for. The slowdown lasts for as long as one of its members
  /// runs, also when this one has ended.
  public let root: ProcessRecord.Key
  /// What it was called then. The name may be stored.
  public let name: String
  /// Everything that is slow because of this, as far as it is known.
  public var members: [ProcessRecord.Key]
  /// When the look was taken that has told what runs below the root. Whatever a member has started
  /// later is slow as well.
  public let since: Date

  public var id: ProcessRecord.Key { root }

  public init(root: ProcessRecord.Key, name: String, members: [ProcessRecord.Key], since: Date) {
    self.root = root
    self.name = name
    self.members = members
    self.since = since
  }

  /// This slowdown as it has to be written down when there is a record of an earlier one of the same
  /// process, and so its end is not over yet.
  ///
  /// Whoever is in there may still be slow. So may somebody no look has found yet, and after a crash
  /// only the time tells that. So it goes on from the earlier one, except for the little that tells
  /// the two apart.
  public func after(_ earlier: Slowdown?) -> Slowdown {
    guard let earlier else { return self }
    return Slowdown(
      root: root, name: name,
      members: members + earlier.members.filter { !members.contains($0) },
      since: min(since, earlier.since.addingTimeInterval(-0.001)))
  }

  /// The members that were started since a look, and what they have started, the oldest first.
  ///
  /// Whoever is slow hands that on to whatever they start. But it takes a moment from the look to
  /// the last member being slow, and what was started in that time may run at full speed.
  public func startedSince(
    _ look: Snapshot, in snapshot: Snapshot, planner: CleanupPlanner
  ) -> [ProcessRecord.Key] {
    let known = Set(look.processes.map(\.key))
    let tree = ProcessTree(snapshot.processes)
    // Another look may have written down whom it has found by then.
    var family = members.compactMap { key in tree.process(key.pid) }.filter {
      members.contains($0.key)
    }
    var seen = Set(family.map(\.key))
    var next = family
    while !next.isEmpty {
      next = next.flatMap { tree.children(of: $0.pid) }.filter {
        // The app is not slowed down, nor is what runs in it.
        !known.contains($0.key) && planner.refusal(of: $0) != .protected
          && seen.insert($0.key).inserted
      }
      family += next
    }
    // In a new tab of a terminal, the shell hangs below a program of root.
    return family.filter { !known.contains($0.key) && planner.mayEnd($0) }
      .sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }.map(\.key)
  }
}

extension Session {
  /// Why nobody can slow the Session down as a whole. Its window hardly does anything, and the
  /// next command would run at full speed again. Nil when the Session does its work itself.
  public var cannotSlowDownReason: String? {
    guard !engines.isEmpty || !ownsRoot else { return nil }
    return "Its work runs in the shared \(id.harness.label) service. "
      + "Slow down its processes one by one."
  }
}
