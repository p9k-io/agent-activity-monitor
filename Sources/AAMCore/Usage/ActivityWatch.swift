import Foundation

/// Joins looks into windows and tells how hard each process worked in them.
///
/// One look is too short to tell. A program that waits still does a little now and then, and how
/// much of the time since the last look that takes depends on how often somebody looks.
public struct ActivityWatch: Sendable {
  /// CPU use, in percent of one core, that makes a process busy.
  public static let busyPercent = 2.0
  /// Bytes read from and written to the disk each second that make a process busy. Copying and
  /// downloading hardly need the CPU.
  public static let busyBytesPerSecond = 100_000.0
  /// The least length of a window, in seconds awake.
  public static let shortestWindow: TimeInterval = 10
  /// In a window longer than this, in seconds awake, the average hides a short piece of work.
  static let longestPlainWindow: TimeInterval = 60

  /// A stretch of time and what processes did in it.
  public struct Window: Sendable, Equatable {
    public let start: Date
    public let end: Date
    /// How long the Mac was awake in it, in seconds.
    public let awake: TimeInterval
    /// How hard each process worked. 1 is what makes it busy, by its CPU or by its disk,
    /// whichever is more. A process that is missing did nothing.
    public let load: [ProcessRecord.Key: Double]

    /// Whether its average hides a short piece of work.
    var isLong: Bool { awake > ActivityWatch.longestPlainWindow }

    public init(
      start: Date, end: Date, awake: TimeInterval, load: [ProcessRecord.Key: Double]
    ) {
      self.start = start
      self.end = end
      self.awake = awake
      self.load = load
    }
  }

  /// What a process used since the window began. CPU and disk are kept apart, because only the
  /// larger of the two counts, and which that is shows at the end.
  private struct Work: Sendable {
    /// Percent of one core times seconds.
    var cpu = 0.0
    var bytes = 0.0

    mutating func add(_ usage: ProcessUsage, for seconds: Double) {
      cpu += usage.cpuPercent * seconds
      bytes += usage.diskPerSecond * seconds
    }
  }

  /// The look the current window began with: its date and how long the Mac had been awake.
  private var start: (date: Date, awake: Duration)?
  private var work: [ProcessRecord.Key: Work] = [:]

  public init() {}

  /// Adds what was used from one look to the next.
  ///
  /// - Returns: A finished window with the processes that still run, or nil while it is too
  ///   short to tell.
  public mutating func add(
    _ usage: Usage, from previous: Snapshot, to current: Snapshot
  ) -> Window? {
    let start = start ?? (previous.takenAt, previous.awake)
    self.start = start
    let elapsed = (current.awake - previous.awake).seconds
    for process in current.processes {
      let used = usage[process.key]
      guard used != ProcessUsage() else { continue }
      work[process.key, default: Work()].add(used, for: elapsed)
    }

    let awake = (current.awake - start.awake).seconds
    guard awake >= Self.shortestWindow else { return nil }
    var load: [ProcessRecord.Key: Double] = [:]
    for process in current.processes {
      guard let work = work[process.key] else { continue }
      load[process.key] = Self.load(
        cpuPercent: work.cpu / awake, bytesPerSecond: work.bytes / awake)
    }
    self.start = nil
    work.removeAll(keepingCapacity: true)
    return Window(start: start.date, end: current.takenAt, awake: awake, load: load)
  }

  /// How hard a process works that uses this much, where 1 makes it busy.
  static func load(cpuPercent: Double, bytesPerSecond: Double) -> Double {
    max(cpuPercent / busyPercent, bytesPerSecond / busyBytesPerSecond)
  }

  /// The load that makes a process busy in a window this long.
  ///
  /// In a long window a process may use what would make it busy for one minute, on top of half
  /// as much again as it usually uses. A fixed load would miss two minutes of work in four hours,
  /// and a fixed amount of CPU time would take the usual noise of an idle server for work.
  ///
  /// - Parameters:
  ///   - awake: The length of the window, in seconds awake.
  ///   - quiet: The usual load of the process when it does nothing.
  public static func limit(awake: TimeInterval, quiet: Double) -> Double {
    min(1, longestPlainWindow / awake + 1.5 * quiet)
  }
}
