import Foundation

/// How far back the history is shown.
public enum HistoryPeriod: String, Sendable, CaseIterable, Identifiable {
  case day, week, month

  /// A place on the time axis that says when it is.
  public struct Mark: Sendable, Equatable {
    public let moment: Date
    public let label: String
  }

  public var id: Self { self }

  public var label: String {
    switch self {
    case .day: "24 hours"
    case .week: "7 days"
    case .month: "30 days"
    }
  }

  private var days: Double {
    switch self {
    case .day: 1
    case .week: 7
    case .month: 30
    }
  }

  /// All of it, also what nothing is known about.
  public func interval(until now: Date) -> DateInterval {
    DateInterval(start: now.addingTimeInterval(-days * 86_400), end: now)
  }

  /// Few enough to read: a day every four hours, a week where its days begin and a month where its
  /// weeks do.
  ///
  /// - Parameter margin: The time at the beginning in which the label has no room, because it is
  ///   centered under its mark.
  public func marks(
    in interval: DateInterval, margin: TimeInterval = 0, calendar: Calendar = .current,
    locale: Locale = .current
  ) -> [Mark] {
    let days = Self.days(in: interval, calendar: calendar)
    let first = interval.start.addingTimeInterval(margin)
    func hasRoom(_ moment: Date) -> Bool { first <= moment && moment <= interval.end }
    switch self {
    case .day:
      let hours = days.flatMap { day in
        stride(from: 0, to: 24, by: 4).compactMap {
          calendar.date(bySettingHour: $0, minute: 0, second: 0, of: day)
        }
      }
      return hours.filter(hasRoom).map {
        Mark(moment: $0, label: Format.timeOfDay($0, calendar: calendar, locale: locale))
      }
    case .week, .month:
      return days.filter(hasRoom)
        .filter {
          self == .week || calendar.component(.weekday, from: $0) == calendar.firstWeekday
        }
        .map { Mark(moment: $0, label: Format.date($0, calendar: calendar)) }
    }
  }

  /// Where each day begins that has a part in a time.
  private static func days(in interval: DateInterval, calendar: Calendar) -> [Date] {
    Array(
      sequence(first: calendar.startOfDay(for: interval.start)) { day in
        calendar.date(byAdding: .day, value: 1, to: day).map(calendar.startOfDay)
      }
      .prefix { $0 <= interval.end })
  }
}
