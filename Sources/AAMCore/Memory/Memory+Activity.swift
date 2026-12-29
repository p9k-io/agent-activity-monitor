import Foundation

/// How long a process has done nothing. The dates are those of the clock, so the hours the Mac
/// slept count as well.
public enum IdleTime: Sendable, Equatable {
  /// Nobody watches the process, so nobody can tell.
  case notWatched
  /// It is working, without a break since the date. Nil when nobody can tell since when.
  case busy(since: Date?)
  /// It has done nothing since the date. Unless `exactly`, that may have begun earlier, before
  /// anybody watched.
  case idle(since: Date, exactly: Bool)
}

/// How much more memory a process holds than when it had settled.
public struct MemoryGrowth: Sendable, Equatable {
  public let from: UInt64
  public let to: UInt64
  public let since: Date

  public init(from: UInt64, to: UInt64, since: Date) {
    self.from = from
    self.to = to
    self.since = since
  }
}

extension Memory {
  /// What is known about the work of one process.
  public struct Activity: Sendable, Equatable {
    /// When it last worked, or when it had stopped at the latest.
    public var lastBusyAt: Date
    /// Whether it was seen to work at `lastBusyAt`. Otherwise it may have stopped earlier.
    public var isExact: Bool
    /// When the work it does without a break began. Nil when it does none, or when nobody can
    /// tell since when.
    public var busySince: Date?
    /// The load it usually has while it does nothing. Nil until it was seen doing nothing.
    public var quiet: Double?
    /// The CPU time it and its finished children had used at `activityAsOf`, or when it was
    /// first seen if that was later. What it uses while nobody looks shows in the difference.
    public var cpu: Duration
    /// The bytes it had read and written by then.
    public var disk: UInt64
    /// Nil while it is starting up.
    public var settled: Settled?

    public init(
      lastBusyAt: Date, isExact: Bool, busySince: Date? = nil, quiet: Double? = nil,
      cpu: Duration = .zero, disk: UInt64 = 0, settled: Settled? = nil
    ) {
      self.lastBusyAt = lastBusyAt
      self.isExact = isExact
      self.busySince = busySince
      self.quiet = quiet
      self.cpu = cpu
      self.disk = disk
      self.settled = settled
    }
  }

  /// The memory a process held once it had started up, or when it was first seen if that was
  /// later.
  public struct Settled: Sendable, Equatable {
    public let bytes: UInt64
    public let at: Date

    public init(bytes: UInt64, at: Date) {
      self.bytes = bytes
      self.at = at
    }
  }

  /// How long a process counts as working after it was last seen to, in seconds. Windows end
  /// a little more than ten seconds apart, so one that goes on working never reaches it.
  private static let busyFor: TimeInterval = 30
  /// How long a program may take to start up, in seconds. What it takes in memory until then is
  /// what it needs, not growth.
  private static let startingUp: TimeInterval = 600
  /// A process that holds twice as much as when it settled has grown, if that is at least this
  /// much more. Two gigabytes.
  private static let leastGrowth: UInt64 = 2 << 30

  /// Begins to watch the processes of the user that nobody has watched before, and notes the
  /// memory of those that have started up.
  ///
  /// - Parameter previous: When the look before this one was taken. A process that started since
  ///   then has just been at work. What an older one did, nobody can tell, and at the first look
  ///   that holds for all of them.
  public mutating func watch(_ snapshot: Snapshot, after previous: Date?, ownUser: UInt32) {
    let now = snapshot.takenAt
    let new = previous?.addingTimeInterval(-UsageMeter.listingDelay) ?? .distantFuture
    for process in snapshot.processes where process.userID == ownUser {
      let known = activity[process.key]
      let settles =
        known?.settled == nil && now.timeIntervalSince(process.startedAt) >= Self.startingUp
      guard known == nil || settles else { continue }
      var noted =
        known
        ?? Activity(
          lastBusyAt: now, isExact: process.startedAt >= new, cpu: process.usedCPUTime,
          disk: process.movedBytes)
      if settles {
        noted.settled = Settled(bytes: process.memoryBytes, at: now)
      }
      activity[process.key] = noted
    }
  }

  /// Remembers who worked in a window that ended with this snapshot. What no longer runs is
  /// forgotten.
  public mutating func absorb(
    _ window: ActivityWatch.Window, in snapshot: Snapshot, ownUser: UInt32
  ) {
    watch(snapshot, after: window.start, ownUser: ownUser)
    judge(window, in: snapshot, wasWatched: true)
  }

  /// Judges the time since `activityAsOf`, in which nobody looked, as one window.
  ///
  /// Who used more in it than while doing nothing has worked at some moment, and nobody can tell
  /// when. Everybody else keeps the Idle time it had. What cannot be compared is forgotten, and
  /// so is what no longer runs.
  ///
  /// - Returns: Whether activity had to start over, invalidating all saved totals.
  @discardableResult
  public mutating func catchUp(with snapshot: Snapshot) -> Bool {
    guard let start = activityAsOf, let before = activityAwake, snapshot.awake >= before else {
      // Nothing to compare with, or the Mac was started again meanwhile.
      activity = [:]
      activityAsOf = snapshot.takenAt
      activityAwake = snapshot.awake
      return true
    }
    let awake = (snapshot.awake - before).seconds
    guard awake >= ActivityWatch.shortestWindow else { return false }
    var load: [ProcessRecord.Key: Double] = [:]
    for process in snapshot.processes {
      guard let known = activity[process.key] else { continue }
      let (cpu, bytes) = (process.usedCPUTime, process.movedBytes)
      // Totals that are lower began anew, as when a process replaces its program.
      guard cpu >= known.cpu, bytes >= known.disk else {
        activity[process.key] = nil
        continue
      }
      load[process.key] = ActivityWatch.load(
        cpuPercent: (cpu - known.cpu).seconds / awake * 100,
        bytesPerSecond: Double(bytes - known.disk) / awake)
    }
    judge(
      ActivityWatch.Window(start: start, end: snapshot.takenAt, awake: awake, load: load),
      in: snapshot, wasWatched: false)
    return false
  }

  /// Notes who works in the moment the command line tool measures. It is too short to tell
  /// anything about the others.
  public mutating func absorb(_ usage: Usage, in snapshot: Snapshot, ownUser: UInt32) {
    for process in snapshot.processes where process.userID == ownUser {
      let used = usage[process.key]
      let load = ActivityWatch.load(
        cpuPercent: used.cpuPercent, bytesPerSecond: used.diskPerSecond)
      guard load >= 1 else { continue }
      var known =
        activity[process.key] ?? Activity(lastBusyAt: snapshot.takenAt, isExact: true)
      known.lastBusyAt = snapshot.takenAt
      known.isExact = true
      activity[process.key] = known
    }
  }

  /// How long a process has done nothing. A process nobody saw working is idle for as long as it
  /// was watched, at least.
  public func idleTime(of key: ProcessRecord.Key, now: Date) -> IdleTime {
    guard let known = activity[key] else { return .notWatched }
    if known.isExact, now.timeIntervalSince(known.lastBusyAt) < Self.busyFor {
      return .busy(since: known.busySince)
    }
    return .idle(since: known.lastBusyAt, exactly: known.isExact)
  }

  /// How much a process has grown since it settled. Nil until it holds twice as much and two
  /// gigabytes more, and again when it gives that back.
  public func growth(of process: ProcessRecord) -> MemoryGrowth? {
    guard let settled = activity[process.key]?.settled else { return nil }
    let held = process.memoryBytes
    guard held / 2 >= settled.bytes, held - settled.bytes >= Self.leastGrowth else { return nil }
    return MemoryGrowth(from: settled.bytes, to: held, since: settled.at)
  }

  /// - Parameter wasWatched: False when nobody can tell at what moment of the window a process
  ///   worked.
  private mutating func judge(
    _ window: ActivityWatch.Window, in snapshot: Snapshot, wasWatched: Bool
  ) {
    var present: [ProcessRecord.Key: Activity] = [:]
    present.reserveCapacity(activity.count)
    for process in snapshot.processes {
      guard var known = activity[process.key] else { continue }
      known.judge(
        process, load: window.load[process.key] ?? 0, in: window, wasWatched: wasWatched)
      present[process.key] = known
    }
    activity = present
    activityAsOf = window.end
    activityAwake = snapshot.awake
  }
}

extension Memory.Activity {
  /// How much the latest quiet window counts for the usual load.
  private static let weight = 0.1
  /// The longest window work can go on through without a break, in seconds awake. In a longer one
  /// the average hides breaks. It covers the time between two saves of the app, so that the
  /// command line tool can tell as well.
  private static let longestUnbroken: TimeInterval = 300

  /// Notes whether the process worked in a window, and what it has used by the end of it.
  fileprivate mutating func judge(
    _ process: ProcessRecord, load: Double, in window: ActivityWatch.Window, wasWatched: Bool
  ) {
    if load >= ActivityWatch.limit(awake: window.awake, quiet: quiet ?? 0) {
      lastBusyAt = window.end
      isExact = wasWatched
      let isUnbroken = load >= 1 && window.awake <= Self.longestUnbroken
      busySince = isUnbroken ? busySince ?? max(window.start, process.startedAt) : nil
    } else {
      // A window it worked or started in is not a quiet one from beginning to end.
      if !window.isLong, lastBusyAt <= window.start {
        quiet = quiet.map { $0 + Self.weight * (load - $0) } ?? load
      }
      busySince = nil
      // The clock may have been set back.
      lastBusyAt = min(lastBusyAt, window.end)
    }
    cpu = process.usedCPUTime
    disk = process.movedBytes
  }
}

extension ProcessRecord {
  /// The CPU time the process and its finished children have used.
  fileprivate var usedCPUTime: Duration {
    cpuTime + (countsChildrenTwice ? collectedCPUTime / 2 : collectedCPUTime)
  }

  fileprivate var movedBytes: UInt64 {
    disk.map { $0.read + $0.written } ?? 0
  }
}
