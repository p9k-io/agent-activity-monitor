import Foundation

/// What a person chose in the chart of the history, to see what ran then.
///
/// It is a time and not a place in the chart, so it stays what it is while new minutes come in, and
/// in a longer or shorter period.
public enum HistoryChoice: Sendable, Hashable {
  /// The last minutes before the Mac was started. They tell what ran when it froze.
  case start(Date)
  /// All of a time in which the Mac was overloaded.
  case overload(DateInterval)
  /// One step of the course.
  case step(DateInterval)

  public enum Direction: Sendable {
    case previous, next
  }

  /// Where it begins, and which of those that begin together goes first.
  private var place: (Date, Int) {
    switch self {
    case .start(let moment): (moment, 0)
    case .overload(let period): (period.start, 1)
    case .step(let period): (period.start, 2)
    }
  }

  fileprivate func isBefore(_ other: Self) -> Bool { place < other.place }
}

extension LoadHistory {
  /// How far a start can move and still be the same one. The system tells it by the clock, so it
  /// moves whenever the clock is set.
  private static let sameStart: TimeInterval = 5

  /// What the pointer is at. Nil where nobody knows what went on.
  ///
  /// A start and an overload are narrow, and they are what a person looks for. So they are chosen
  /// from a few points away: the nearer one, and the start when both are as near.
  ///
  /// - Parameter reach: The time that those few points stand for.
  public func choice(at moment: Date, within reach: TimeInterval) -> HistoryChoice? {
    func distance(to period: DateInterval) -> TimeInterval {
      max(0, period.start.timeIntervalSince(moment), moment.timeIntervalSince(period.end))
    }
    let marked =
      starts.map {
        (choice: HistoryChoice.start($0), distance: distance(to: DateInterval(start: $0, end: $0)))
      }
      + overloads.map { (choice: .overload($0.period), distance: distance(to: $0.period)) }
    // Of several that are as near, this is the first in the list.
    if let nearest = marked.min(by: { $0.distance < $1.distance }), nearest.distance <= reach {
      return nearest.choice
    }
    let step = course.joined().first { $0.period.start <= moment && moment < $0.period.end }
    return step.map { .step($0.period) }
  }

  /// What a key goes on to: everything that can be chosen comes in the order of time, so that the
  /// starts and the overloads can be reached without a pointer too. At the end it stays where it
  /// is, and with nothing chosen it begins at the end it comes from.
  public func choice(
    _ direction: HistoryChoice.Direction, from chosen: HistoryChoice?
  ) -> HistoryChoice? {
    let all =
      (starts.map(HistoryChoice.start) + overloads.map { .overload($0.period) }
      + course.joined().map { .step($0.period) }).sorted { $0.isBefore($1) }
    guard let chosen else { return direction == .next ? all.first : all.last }
    return switch direction {
    case .next: all.first { chosen.isBefore($0) } ?? chosen
    case .previous: all.last { $0.isBefore(chosen) } ?? chosen
    }
  }

  /// What was chosen before, in this history: an overload may have gone on since. Nil when it does
  /// not lie in the period any more.
  public func choice(_ chosen: HistoryChoice, in period: DateInterval) -> HistoryChoice? {
    switch chosen {
    case .start(let moment):
      starts.first { abs($0.timeIntervalSince(moment)) <= Self.sameStart }.map { .start($0) }
    case .overload(let time):
      overloads.first { $0.period.overlaps(time) }.map { .overload($0.period) }
    case .step(let time):
      time.overlaps(period) ? chosen : nil
    }
  }
}

extension DateInterval {
  /// Whether the two have some time in common. `intersects` also says so of two that follow each
  /// other.
  func overlaps(_ other: DateInterval) -> Bool { start < other.end && other.start < end }
}
