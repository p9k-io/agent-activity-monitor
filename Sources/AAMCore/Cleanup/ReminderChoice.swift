import Foundation

/// Whether a person is reminded that something can go and how often, as the one thing they choose.
public enum ReminderChoice: Sendable, Hashable, CaseIterable {
  case off
  case everyDay
  case everyMonday

  public var label: String {
    switch self {
    case .off: "Off"
    case .everyDay: "Every day"
    case .everyMonday: "Every Monday"
    }
  }
}

extension ReminderSettings {
  /// The hour stays what it was, whatever a person chooses here.
  public var choice: ReminderChoice {
    get {
      guard isOn else { return .off }
      return switch frequency {
      case .daily: .everyDay
      case .everyMonday: .everyMonday
      }
    }
    set {
      isOn = newValue != .off
      switch newValue {
      case .off: break
      case .everyDay: frequency = .daily
      case .everyMonday: frequency = .everyMonday
      }
    }
  }
}

extension Format {
  /// An hour of the day, the way the clock is read in the region of the person: `9:00`, `9:00 AM`.
  ///
  /// - Parameter hour: From 0 to 23. What is outside of that is taken for the nearest one.
  public static func hour(_ hour: Int, locale: Locale = .current) -> String {
    // On a day on which no clock is changed, each of them is there once.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let start = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
    return timeOfDay(
      start.addingTimeInterval(TimeInterval(min(max(hour, 0), 23)) * 3600), calendar: calendar,
      locale: locale)
  }
}
