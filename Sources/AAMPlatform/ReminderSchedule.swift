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
  private static let shownDayKey = "lastReminderScheduledLocalDay"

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
    // A choice made after setting the clock back can be earlier than the last delivery.
    guard let last, last <= now, let shown = date(Self.shownKey), shown <= last else {
      return true
    }
    if let day = date(Self.shownDayKey) {
      // Crossing the date line can repeat an earlier day as well. A change of hour must
      // never move the schedule back past the day already covered.
      return localDay(of: due, in: calendar) > day
    }
    // Older versions kept only the delivery time when the hour changed.
    if shown < last {
      return calendar.startOfDay(for: due) > calendar.startOfDay(for: shown)
    }
    return true
  }

  /// Midnight in GMT stands for the same calendar day wherever the Mac goes next.
  private func localDay(of date: Date, in calendar: Calendar) -> Date {
    var utc = calendar
    utc.timeZone = .gmt
    return utc.startOfDay(for: date + Double(calendar.timeZone.secondsFromGMT(for: date)))
  }

  /// Older versions kept just the delivery time and offset. Recover the day before a change
  /// of settings or a quiet check replaces the last record of that delivery.
  private func recoverShownDay(for old: ReminderSettings) {
    guard date(Self.shownDayKey) == nil, let shown = date(Self.shownKey), shown == date(Self.key)
    else { return }
    var original = calendar
    if let offset = defaults.object(forKey: Self.offsetKey) as? Int,
      let zone = TimeZone(secondsFromGMT: offset)
    {
      original.timeZone = zone
    }
    if let due = reminder.lastTime(for: old, until: shown, in: original) {
      defaults.set(localDay(of: due, in: original), forKey: Self.shownDayKey)
    }
  }

  private func date(_ key: String) -> Date? { defaults.object(forKey: key) as? Date }

  /// Takes in what a person has chosen instead of what they had chosen before. A reminder counts from
  /// that moment on, so nothing is due any more that would have been before. Call it as soon as they
  /// have chosen: the next look may be a night away.
  public func didChoose(
    _ new: ReminderSettings, insteadOf old: ReminderSettings, now: Date
  ) {
    if new != old {
      recoverShownDay(for: old)
      defaults.set(now, forKey: Self.key)
      defaults.removeObject(forKey: Self.offsetKey)
    }
  }

  /// What a person is told now. It is not time again until the next one is due, also when there was
  /// too little to say.
  ///
  /// - Parameter canGo: What the look has found out. When that is nil it stays time.
  /// - Returns: Nil when there is nothing to say.
  public func remind(
    of canGo: [StaleFinding]?, for settings: ReminderSettings, now: Date
  ) -> (title: String, text: String)? {
    guard let canGo,
      let due = reminder.due(settings, lastSentAt: date(Self.key), now: now, calendar: calendar)
    else { return nil }
    let text = reminder.text(for: canGo)
    if text == nil { recoverShownDay(for: settings) }
    defaults.set(now, forKey: Self.key)
    defaults.set(calendar.timeZone.secondsFromGMT(for: now), forKey: Self.offsetKey)
    guard let text else { return nil }
    // A message after midnight can still belong to the previous day.
    defaults.set(localDay(of: due, in: calendar), forKey: Self.shownDayKey)
    defaults.set(now, forKey: Self.shownKey)
    return (reminder.title(for: canGo), text)
  }
}
