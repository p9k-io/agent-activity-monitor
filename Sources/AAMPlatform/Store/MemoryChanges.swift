import AAMCore
import Foundation

/// What has to be written so that the file says what memory does, as far as it is worth it.
///
/// Memory changes at every look, most of it in ways that make no difference later: a Session was
/// seen once more, an idle process used another millisecond. The disk is spared those.
struct MemoryChanges {
  struct Rows<Key: Hashable, Entry> {
    private(set) var written: [(key: Key, entry: Entry)] = []
    private(set) var removed: [Key] = []

    var isEmpty: Bool { written.isEmpty && removed.isEmpty }

    fileprivate init() {}

    /// - Parameter isDue: Whether an entry is worth a row, given the one that was saved.
    fileprivate init(
      from saved: [Key: Entry], to entries: [Key: Entry],
      isDue: (Key, Entry, _ saved: Entry?) -> Bool
    ) {
      for (key, entry) in entries where isDue(key, entry, saved[key]) {
        written.append((key, entry))
      }
      for key in saved.keys where entries[key] == nil {
        removed.append(key)
      }
    }

    /// What was not worth a row stays as it was saved, so that small changes add up.
    fileprivate func apply(_ save: (Key, Entry?) -> Void) {
      for (key, entry) in written { save(key, entry) }
      for key in removed { save(key, nil) }
    }
  }

  /// How old a process has to be, in seconds.
  private static let leastAge: TimeInterval = 60
  /// How often it is worth a row that a Session was seen again, in seconds.
  private static let seenEvery: TimeInterval = 600
  private static let leastCPUTime = Duration.milliseconds(100)
  private static let leastBytes: UInt64 = 100_000
  /// A usual load that is off by this much hides less than 0.03 % of a core.
  private static let leastLoad = 0.01

  let sessions: Rows<SessionID, Memory.PastSession>
  let lineage: Rows<ProcessRecord.Key, Memory.Lineage>
  private(set) var activity = Rows<ProcessRecord.Key, Memory.Activity>()
  /// When activity was judged, if that changed.
  private(set) var judged: (asOf: Date?, awake: Duration?)?

  var isEmpty: Bool {
    sessions.isEmpty && lineage.isEmpty && activity.isEmpty && judged == nil
  }

  init(from saved: Memory, to memory: Memory, includingActivity: Bool, now: Date) {
    // A little below zero is one that started while the processes were being listed. What a clock
    // that was set back has put further in the future is not new.
    func isYoung(_ key: ProcessRecord.Key) -> Bool {
      abs(now.timeIntervalSince(key.startedAt)) < Self.leastAge
    }
    sessions = Rows(from: saved.sessions.byID, to: memory.sessions.byID) { _, session, saved in
      saved.map { Self.isDue(session, after: $0) } ?? true
    }
    lineage = Rows(from: saved.lineage, to: memory.lineage) { key, lineage, saved in
      saved.map { lineage != $0 } ?? !isYoung(key)
    }
    guard includingActivity else { return }
    activity = Rows(from: saved.activity, to: memory.activity) { key, activity, saved in
      saved.map { Self.isDue(activity, after: $0) } ?? !isYoung(key)
    }
    if (memory.activityAsOf, memory.activityAwake) != (saved.activityAsOf, saved.activityAwake) {
      judged = (memory.activityAsOf, memory.activityAwake)
    }
  }

  func apply(to saved: inout Memory) {
    sessions.apply { saved.sessions[$0] = $1 }
    lineage.apply { saved.lineage[$0] = $1 }
    activity.apply { saved.activity[$0] = $1 }
    if let judged {
      (saved.activityAsOf, saved.activityAwake) = judged
    }
  }

  private static func isDue(
    _ session: Memory.PastSession, after saved: Memory.PastSession
  ) -> Bool {
    var seenAgain = saved
    seenAgain.lastSeenAt = session.lastSeenAt
    return session != seenAgain
      || abs(session.lastSeenAt.timeIntervalSince(saved.lastSeenAt)) >= seenEvery
  }

  private static func isDue(_ activity: Memory.Activity, after saved: Memory.Activity) -> Bool {
    var used = saved
    (used.cpu, used.disk, used.quiet) = (activity.cpu, activity.disk, activity.quiet)
    // Totals that fell began anew, as when a process replaces its program.
    return activity != used || activity.cpu < saved.cpu || activity.disk < saved.disk
      || activity.cpu - saved.cpu >= leastCPUTime || activity.disk - saved.disk >= leastBytes
      || hasMoved(activity.quiet, from: saved.quiet)
  }

  /// A process whose load went down while it uses nothing would otherwise be judged by the old
  /// one for good, and get away with that much work.
  private static func hasMoved(_ quiet: Double?, from saved: Double?) -> Bool {
    guard let quiet, let saved else { return quiet != saved }
    return abs(quiet - saved) >= leastLoad
  }
}
