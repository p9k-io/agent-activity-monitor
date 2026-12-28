import Foundation

/// Everything the section History shows, read at once, so that the chart and the tables are always
/// about the same time.
public struct HistoryReading: Sendable, Equatable {
  public let period: HistoryPeriod
  /// The period itself, up to when it was read.
  public let interval: DateInterval
  /// The Mac all of this is about.
  public let mac: MachineSize
  public let load: LoadHistory
  public let programs: ProgramReport
  public let projects: UsageReport
  /// What had been chosen when somebody asked.
  let asked: HistoryChoice?
  /// What is known by now about that. Nil when it does not lie in the period.
  public let chosen: ChosenTime?

  /// - Parameter choice: What is chosen in what is on show now.
  public init(
    of period: HistoryPeriod, until now: Date, on mac: MachineSize, choice: HistoryChoice?,
    in source: some HistorySource
  ) throws {
    let interval = period.interval(until: now)
    let load = try source.loadHistory(of: interval, mostSteps: Self.mostSteps)
    self.period = period
    self.interval = interval
    self.mac = mac
    self.load = load
    programs = try source.programReport(for: interval)
    projects = try source.usageReport(since: interval.start)
    asked = choice
    chosen = try choice.flatMap { load.choice($0, in: interval) }
      .map { try ChosenTime($0, in: source) }
  }

  /// About as many as the chart has points for.
  private static let mostSteps = 300
}

/// What the section History shows, and which answers still belong there.
///
/// Reading takes a moment, and a person goes on choosing meanwhile. An answer to a question that
/// is over is thrown away, and until there is a new one the last one stays on show.
public struct HistoryState: Sendable, Equatable {
  /// What a person asked for. What is on show can still be about another period.
  public var period = HistoryPeriod.day
  public var resource = Resource.cpu
  /// What is on show. Nil until the first answer is there.
  public private(set) var reading: HistoryReading?
  public private(set) var choice: HistoryChoice?
  /// What is on show about what is chosen. Until the answer is there, it is about what was chosen
  /// before.
  public private(set) var chosen: ChosenTime?
  /// Whether the last question got no answer.
  public private(set) var isUnavailable = false

  public init() {}

  /// What is chosen and has not been asked about yet.
  public var unanswered: HistoryChoice? { chosen?.choice == choice ? nil : choice }

  public mutating func show(_ answer: HistoryReading) {
    guard answer.period == period else { return }
    reading = answer
    isUnavailable = false
    if choice == answer.asked {
      choice = answer.chosen?.choice
      chosen = answer.chosen
    } else {
      // Something else was chosen since, in what was on show until now.
      choose(choice.flatMap { answer.load.choice($0, in: answer.interval) })
    }
  }

  public mutating func show(_ answer: ChosenTime) {
    guard answer.choice == choice else { return }
    chosen = answer
  }

  /// Call when a question about a period got no answer.
  public mutating func fail(for period: HistoryPeriod) {
    guard period == self.period else { return }
    isUnavailable = true
  }

  // MARK: Choosing

  /// Chooses what the pointer is at.
  ///
  /// - Parameter reach: The time that the few points stand for from which something narrow can be
  ///   chosen.
  public mutating func choose(at moment: Date, within reach: TimeInterval) {
    choose(reading?.load.choice(at: moment, within: reach))
  }

  /// Chooses what a key goes on to.
  public mutating func choose(_ direction: HistoryChoice.Direction) {
    choose(reading?.load.choice(direction, from: choice))
  }

  public mutating func chooseNothing() { choose(nil) }

  private mutating func choose(_ choice: HistoryChoice?) {
    self.choice = choice
    if choice == nil { chosen = nil }
  }
}
