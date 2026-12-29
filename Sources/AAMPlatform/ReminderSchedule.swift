import AAMCore
import Foundation

/// Sees to it that a reminder of what can go comes once when it is due, also when the app was
/// started again in between.
///
/// When the last one was, or since when they count, is no setting, because nobody has chosen it. So it
/// has a place of its own in the app's preferences.
public struct ReminderSchedule {
  private static let key = "lastReminderAt"
  private static let offsetKey = "lastReminderSecondsFromGMT"
  /// When a person was told something the last time. After that they may have chosen another hour.
  private static let shownKey = "lastReminderShownAt"

  private let defaults: UserDefaults
  private let calendar: Calendar
  private let reminder = CleanupReminder()

  public init(in defaults: UserDefaults, calendar: Calendar = .autoupdatingCurrent) {
    self.defaults = defaults
    self.calendar = calendar
  }

  /// Whether the next look has to find out what can go.
  ///
  /// - Parameters:
  ///   - canNotify: Whether macOS shows what the app has to say. It is not time for as long as it does
  ///     not, or has not answered: nobody would see it, and it would be gone for that day.
  ///   - launch: What the latest look has known of launchd. It is not time before there was an answer
  ///     either: nothing can go until then, so there would be nothing to say.
  public func isTime(
    _ settings: ReminderSettings, canNotify: Bool?, launch: LaunchState?, now: Date
  ) -> Bool {
    let last = date(Self.key)
    guard canNotify == true, launch != nil,
      let due = reminder.due(settings, lastSentAt: last, now: now, calendar: calendar)
    else { return false }
    if let last, last <= now, let offset = defaults.object(forKey: Self.offsetKey) as? Int {
      // Travelling west can bring the same hour round again. Compare the two local clock
      // readings, including the hour: a late reminder after midnight still leaves today's due.
      let difference = Double(offset) - Double(calendar.timeZone.secondsFromGMT(for: due))
      if last + difference >= due { return false }
    }
    return !hasMoved(to: due, since: last)
  }

  /// Whether a person was reminded on the day on which this one was due, and has chosen its time
  /// after that. One a day is what they have asked for. The day of the look says nothing about that:
  /// it may be the next one by then.
  private func hasMoved(to due: Date, since last: Date?) -> Bool {
    guard let last, let shown = date(Self.shownKey) else { return false }
    return shown < last && calendar.isDate(shown, inSameDayAs: due)
  }

  private func date(_ key: String) -> Date? { defaults.object(forKey: key) as? Date }

  /// Takes in what a person has chosen instead of what they had chosen before. A reminder counts from
  /// that moment on, so nothing is due any more that would have been before. Call it as soon as they
  /// have chosen: the next look may be a night away.
  public func didChoose(
    _ new: ReminderSettings, insteadOf old: ReminderSettings, now: Date
  ) {
    if new != old {
      defaults.set(now, forKey: Self.key)
      defaults.removeObject(forKey: Self.offsetKey)
    }
  }

  /// What a person is told now. It is not time again until the next one is due, also when there was
  /// too little to say.
  ///
  /// - Parameter canGo: What the look has found out. When that is nil it stays time.
  /// - Returns: Nil when there is nothing to say.
  public func remind(of canGo: [StaleFinding]?, now: Date) -> (title: String, text: String)? {
    guard let canGo else { return nil }
    defaults.set(now, forKey: Self.key)
    defaults.set(calendar.timeZone.secondsFromGMT(for: now), forKey: Self.offsetKey)
    guard let text = reminder.text(for: canGo) else { return nil }
    defaults.set(now, forKey: Self.shownKey)
    return (reminder.title(for: canGo), text)
  }
}
