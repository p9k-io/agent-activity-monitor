import Foundation

/// History for the first five minutes after a console login. A minute says what looks found
/// in it. History cannot say how many seconds of that minute the monitor was watching.
public struct StartupLoad: Sendable, Equatable {
  public static let duration: TimeInterval = 300

  public struct Summary: Sendable, Equatable {
    /// Mean of the recorded minute averages, across all cores.
    public let cpuPercent: Double
    /// Largest end-of-minute reading, not the peak between readings.
    public let memoryUsed: UInt64
    /// Totals, not rates. Five minutes of large counters may exceed UInt64.
    public let bytesRead: Double
    public let bytesWritten: Double
  }

  public struct NextStep: Sendable, Equatable {
    public let evidence: ProgramTotal
    public let metric: ProgramReport.Order
    public let suggestion: String
  }

  public let login: Date
  /// First known look of the monitor. A bucket containing it may be only partly measured.
  public let monitorStartedAt: Date?
  public let minutes: [MachineMinute]
  /// Includes partial clock minutes at either edge and time still to come.
  public let gaps: [DateInterval]
  public let summary: Summary?
  /// Named programs only, in descending order of recorded CPU time.
  public let programs: [ProgramTotal]
  public let programMinutes: [Date]

  /// `until` is the earliest of now, the next login and the next boot. Inputs are unique
  /// clock minutes. An overlapping bucket cannot be divided after the fact.
  public init(
    login: Date, until: Date, minutes: [MachineMinute],
    programsByMinute: [Date: [ProgramTotal]] = [:], monitorStartedAt: Date? = nil
  ) {
    self.login = login
    self.monitorStartedAt = monitorStartedAt
    let end = login + Self.duration
    let known = minutes.filter {
      $0.start >= login && $0.start + 60 <= min(end, until)
    }.sorted { $0.start < $1.start }
    self.minutes = known
    var cursor = login
    var gaps: [DateInterval] = []
    var totals: [String: ProgramTotal] = [:]
    for minute in known {
      if cursor < minute.start { gaps.append(DateInterval(start: cursor, end: minute.start)) }
      cursor = minute.start + 60
      for row in programsByMinute[minute.start] ?? [] where row.restNumber == 0 {
        var total = row
        if let prior = totals[row.program] {
          total.cpuSeconds += prior.cpuSeconds
          total.peakMemoryBytes = max(total.peakMemoryBytes, prior.peakMemoryBytes)
          total.bytesRead = Self.add(total.bytesRead, prior.bytesRead)
          total.bytesWritten = Self.add(total.bytesWritten, prior.bytesWritten)
        }
        totals[row.program] = total
      }
    }
    if cursor < end { gaps.append(DateInterval(start: cursor, end: end)) }
    self.gaps = gaps
    programMinutes = known.map(\.start).filter { programsByMinute[$0]?.isEmpty == false }
    programs = totals.values.sorted(using: ProgramOrder(by: .cpuTime))
    summary = known.map(\.memoryUsed).max().map { memory in
      Summary(
        cpuPercent: known.reduce(0) { $0 + $1.cpuPercent } / Double(known.count),
        memoryUsed: memory, bytesRead: known.reduce(0) { $0 + Double($1.bytesRead) },
        bytesWritten: known.reduce(0) { $0 + Double($1.bytesWritten) })
    }
  }

  private static func add(_ a: UInt64, _ b: UInt64) -> UInt64 {
    a > UInt64.max - b ? .max : a + b
  }

  /// Only compare machine readings for identical offsets with every enclosed minute present.
  /// Program history ages separately and cannot establish a change for an absent program.
  public func canCompare(with other: Self) -> Bool {
    for load in [self, other] {
      if let start = load.monitorStartedAt, let first = load.minutes.first, start > first.start {
        return false
      }
    }
    let offsets = minutes.map { $0.start.timeIntervalSince(login) }
    return gaps.allSatisfy { $0.duration < 60 }
      && offsets == other.minutes.map { $0.start.timeIntervalSince(other.login) }
  }

  /// These are questions about the largest recorded amounts, not diagnoses of a delay.
  public var nextSteps: [NextStep] {
    let suggestions: [(ProgramReport.Order, String)] = [
      (.cpuTime, "Check whether this program is set to open at login."),
      (.peakMemory, "Check how many windows this program restores at login."),
      (.bytesMoved, "Check whether this program was syncing or indexing files."),
    ]
    return suggestions.compactMap { metric, suggestion in
      guard let leader = programs.max(by: { $0.amount(for: metric) < $1.amount(for: metric) }),
        leader.amount(for: metric) > 0
      else { return nil }
      return NextStep(evidence: leader, metric: metric, suggestion: suggestion)
    }
  }
}

public struct StartupReport: Sendable, Equatable {
  public enum Comparison: Sendable, Equatable {
    case unknownBoot, firstRecordedBoot, repeatedLogin, incompleteOrDifferentCoverage,
      matchingMinutes
  }

  public let current: StartupLoad
  public let previous: StartupLoad?
  public let comparison: Comparison
  public let changes: StartupChanges?

  public init(
    current: StartupLoad, previous: StartupLoad?, bootKnown: Bool, repeatedLogin: Bool = false,
    changes: StartupChanges? = nil
  ) {
    self.changes = bootKnown && !repeatedLogin && previous != nil ? changes : nil
    self.current = current
    self.previous = bootKnown ? previous : nil
    if !bootKnown {
      comparison = .unknownBoot
    } else if repeatedLogin {
      comparison = .repeatedLogin
    } else if let previous {
      comparison =
        current.canCompare(with: previous) ? .matchingMinutes : .incompleteOrDifferentCoverage
    } else {
      comparison = .firstRecordedBoot
    }
  }
}
