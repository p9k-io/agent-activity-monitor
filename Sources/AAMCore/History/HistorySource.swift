import Foundation

/// Where the history is read: the store of the app, or made-up data to look at.
public protocol HistorySource: Sendable {
  /// How the load of the whole Mac went in a period.
  func loadHistory(of period: DateInterval, mostSteps: Int) throws -> LoadHistory

  /// What each program used in a period, and which time that is really about.
  func programReport(for period: DateInterval) throws -> ProgramReport

  /// Where CPU time went since `start`, per Project and Session.
  func usageReport(since start: Date) throws -> UsageReport

  /// Where the last minute begins that is known and was over at a moment. Nil when none is.
  ///
  /// The minute in which the Mac was started is not the last one before the start: it may be about
  /// what came after it.
  func lastMinute(before moment: Date) throws -> Date?

  /// The overloads that have a part in a period, each as long as it was.
  func overloads(touching period: DateInterval) throws -> [LoadHistory.OverloadedTime]
}

extension ChosenTime {
  /// How much of what is known before a start tells what led to it.
  private static let lastMinutes: TimeInterval = 300

  /// Reads what is known about a time.
  ///
  /// The programs say which time they are about, and everything else is told about that one.
  public init(_ choice: HistoryChoice, in source: some HistorySource) throws {
    let asked: DateInterval
    switch choice {
    case .overload(let period), .step(let period):
      asked = period
    case .start(let start):
      guard let minute = try source.lastMinute(before: start) else {
        self.init(
          choice, programs: ProgramReport(period: nil, programs: []), machine: nil, overloads: [])
        return
      }
      asked = DateInterval(
        start: minute.addingTimeInterval(60 - Self.lastMinutes), duration: Self.lastMinutes)
    }
    let programs = try source.programReport(for: asked)
    let period = programs.period ?? asked
    self.init(
      choice, programs: programs,
      machine: try source.loadHistory(of: period, mostSteps: 1).whole,
      overloads: try source.overloads(touching: period))
  }
}
