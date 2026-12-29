import Foundation

/// When a person wants to be reminded that something can go.
public struct ReminderSettings: Sendable, Equatable {
  public enum Frequency: String, Sendable, Codable, CaseIterable {
    case daily
    case everyMonday
  }

  /// False until a person has asked for it.
  public var isOn: Bool
  public var frequency: Frequency
  /// The hour of the day at which it comes, from 0 to 23.
  public var hour: Int

  public init(isOn: Bool = false, frequency: Frequency = .daily, hour: Int = 9) {
    self.isOn = isOn
    self.frequency = frequency
    self.hour = hour
  }
}

/// What another version did not write has its default.
extension ReminderSettings: Codable {
  private enum CodingKeys: String, CodingKey {
    case isOn, frequency, hour
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = ReminderSettings()
    self.init(
      isOn: try values.decodeIfPresent(Bool.self, forKey: .isOn) ?? defaults.isOn,
      frequency: try values.decodeIfPresent(Frequency.self, forKey: .frequency)
        ?? defaults.frequency,
      hour: try values.decodeIfPresent(Int.self, forKey: .hour) ?? defaults.hour)
  }
}

/// Reminds a person of what they can clean up, when they have asked for that.
public struct CleanupReminder: Sendable {
  /// So many things are worth a reminder however little they hold.
  private static let enoughThings = 5
  /// So much memory is worth one however few things hold it.
  private static let enoughMemory: UInt64 = 500 << 20
  /// One that was missed is left out this long before the next one, which says the same.
  private static let soon: TimeInterval = 3 * 3600
  /// In every calendar the week is counted from Sunday.
  private static let monday = 2

  public init() {}

  /// When the reminder it is time for was due, or nil while it is not time for one. One that nobody
  /// could see because the Mac slept comes as soon as it is awake, unless the next one is near.
  ///
  /// - Parameter lastSentAt: When the last one was due and seen to, also if there was too little to
  ///   tell then: otherwise every look of that day would be asked again. Whatever was due before a
  ///   person has chosen all this counts as seen to as well. Nil when nobody can tell. Then one that
  ///   was due today still comes, and nothing from before.
  public func due(
    _ settings: ReminderSettings, lastSentAt: Date?, now: Date, calendar: Calendar
  ) -> Date? {
    guard settings.isOn, let due = lastTime(for: settings, until: now, in: calendar),
      due == lastTime(for: settings, until: now + Self.soon, in: calendar)
    else { return nil }
    // One from the future was sent before somebody has set the clock back.
    guard let lastSentAt, lastSentAt <= now else {
      return calendar.isDate(due, inSameDayAs: now) ? due : nil
    }
    return lastSentAt < due ? due : nil
  }

  /// The last time up to now at which one was due.
  package func lastTime(
    for settings: ReminderSettings, until now: Date, in calendar: Calendar
  ) -> Date? {
    let hour = min(max(settings.hour, 0), 23)
    let today = calendar.startOfDay(for: now)
    let days = (0...7).lazy.compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
      .filter { day in
        settings.frequency == .daily || calendar.component(.weekday, from: day) == Self.monday
      }
    return days.compactMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
      .first { $0 <= now }
  }

  public func title(for canGo: [StaleFinding]) -> String {
    canGo.count == 1 ? "1 thing can go" : "\(canGo.count) things can go"
  }

  /// What there is to say below the title. Nil when it is not worth a reminder.
  ///
  /// - Parameter canGo: The findings nothing speaks against, so nothing a person has chosen to
  ///   keep.
  public func text(for canGo: [StaleFinding]) -> String? {
    let held = canGo.reduce(0) { $0 + $1.memoryBytes }
    guard canGo.count >= Self.enoughThings || held >= Self.enoughMemory else { return nil }
    return "\(canGo.count == 1 ? "It holds" : "They hold") \(Format.memory(held))."
  }
}
