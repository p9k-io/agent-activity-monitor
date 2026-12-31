import Foundation

/// A fixed window of History, independent of the choice in the History section.
public struct RecentLoad: Sendable {
  public let period: DateInterval
  public let measurements: LoadHistory.Step?
  public let missingMinutes: Int
  public let gaps: [DateInterval]
  public let restarted: Bool
  public let causes: Set<Overload.Cause>
  public let swapStart: UInt64?
  public let swapEnd: UInt64?
  public let cpu: ProgramTotal?
  public let memory: ProgramTotal?
  public let disk: ProgramTotal?

  static let minutes = 10

  public static func period(until now: Date) -> DateInterval {
    let end = now.roundedDown(to: 60)
    return DateInterval(start: end - Double(minutes * 60), end: end)
  }

  public init(until now: Date, in source: (any HistorySource)?) {
    let period = Self.period(until: now)
    self.init(
      period: period,
      history: try? source?.loadHistory(of: period, mostSteps: Self.minutes),
      programs: try? source?.programReport(for: period))
  }

  public init(period: DateInterval, history: LoadHistory?, programs: ProgramReport?) {
    self.period = period
    measurements = history?.whole
    let steps = history?.course.flatMap { $0 } ?? []
    var cursor = period.start
    var missing: [DateInterval] = []
    for step in steps {
      if step.period.start > cursor {
        missing.append(DateInterval(start: cursor, end: step.period.start))
      }
      cursor = step.period.end
    }
    if cursor < period.end { missing.append(DateInterval(start: cursor, end: period.end)) }
    gaps = missing
    missingMinutes = max(0, Self.minutes - steps.count)
    restarted = history?.starts.contains { period.start < $0 && $0 < period.end } == true
    let continuous =
      missingMinutes == 0 && !restarted && history?.course.count == 1
      && history?.whole?.period == period
    swapStart = continuous ? steps.first?.swapUsed : nil
    swapEnd = continuous ? steps.last?.swapUsed : nil
    var observed = Set(history?.overloads.flatMap(\.causes) ?? [])
    if measurements?.pressure == .critical { observed.insert(.memory) }
    causes = observed

    // A report rounded out to hours or missing one end is about a different interval.
    func leader(_ order: ProgramReport.Order) -> ProgramTotal? {
      guard let programs, programs.period == history?.whole?.period, programs.period != nil else {
        return nil
      }
      let comparator = ProgramOrder(by: order)
      return programs.programs.lazy.filter { $0.restNumber == 0 && $0.amount(for: order) > 0 }
        .min { comparator.compare($0, $1) == .orderedAscending }
    }
    cpu = leader(.cpuTime)
    memory = leader(.peakMemory)
    disk = leader(.bytesMoved)
  }

  public var headline: String {
    guard swapStart != nil, !causes.isEmpty else { return "The cause of the slowdown is unknown." }
    if causes.count == 2 { return "Busy cores and memory pressure may explain the slowdown." }
    return causes.contains(.cpu)
      ? "CPU overload may explain the slowdown."
      : "Memory pressure may explain the slowdown."
  }

  /// Use the same findings as Cleanup and what their processes actually hold at this look.
  public static func eligibleBytes(_ offered: [StaleFinding]?, profiles: [ProcessProfile])
    -> UInt64?
  {
    guard let offered else { return nil }
    guard !offered.isEmpty else { return 0 }
    var keys = Set(offered.flatMap(\.processes))
    var bytes: UInt64 = 0
    for profile in profiles where keys.remove(profile.id) != nil {
      if profile.verdict.kind == .canGo && !profile.isKept {
        bytes += profile.process.memoryBytes
      }
    }
    return bytes
  }
}
