import AAMCore
import Foundation

/// Sees to it that a reminder of what can go comes once when it is due, also when the app was
/// started again in between.
///
/// When the last one was, or since when they count, is no setting, because nobody has chosen it. So it
/// has a place of its own in the app's preferences.
public struct ReminderSchedule {
  private static let key = "lastReminderAt"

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
    canNotify == true && launch != nil
      && reminder.isTime(
        settings, lastSentAt: defaults.object(forKey: Self.key) as? Date, now: now,
        calendar: calendar)
  }

  /// Takes in what a person has chosen instead of what they had chosen before. A reminder counts from
  /// that moment on, so nothing is due any more that would have been before. Call it as soon as they
  /// have chosen: the next look may be a night away.
  public func didChoose(
    _ new: ReminderSettings, insteadOf old: ReminderSettings, now: Date
  ) {
    if new != old { defaults.set(now, forKey: Self.key) }
  }

  /// What a person is told now. It is not time again until the next one is due, also when there was
  /// too little to say.
  ///
  /// - Parameter canGo: What the look has found out. When that is nil it stays time.
  /// - Returns: Nil when there is nothing to say.
  public func remind(of canGo: [StaleFinding]?, now: Date) -> (title: String, text: String)? {
    guard let canGo else { return nil }
    defaults.set(now, forKey: Self.key)
    return reminder.text(for: canGo).map { (reminder.title(for: canGo), $0) }
  }
}
