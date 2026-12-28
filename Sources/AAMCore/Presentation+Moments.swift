import Foundation

// How moments are worded, so that everything that names one says it the same way.

extension Format {
  /// The day a moment lies in: `today`, `yesterday`, `21 Dec`.
  ///
  /// - Parameter calendar: Also tells where the person is, and so when their day begins.
  public static func day(_ moment: Date, now: Date, calendar: Calendar = .current) -> String {
    if calendar.isDate(moment, inSameDayAs: now) { return "today" }
    if let dayBefore = calendar.date(byAdding: .day, value: -1, to: now),
      calendar.isDate(moment, inSameDayAs: dayBefore)
    {
      return "yesterday"
    }
    return date(moment, calendar: calendar)
  }

  /// The day by its date: `21 Dec`. It stands among English words, whatever the region writes. The
  /// numbers alone, which is how some write it, would not be read as a day there.
  static func date(_ moment: Date, calendar: Calendar) -> String {
    Date.VerbatimFormatStyle(
      format: "\(day: .defaultDigits) \(month: .abbreviated)",
      locale: Locale(identifier: "en_US_POSIX"), timeZone: calendar.timeZone, calendar: calendar
    ).format(moment)
  }

  /// The time of day, the way the clock is read in the region of the person: `7:58`, `7:58 AM`.
  public static func timeOfDay(
    _ moment: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    moment.formatted(
      Date.FormatStyle(
        date: .omitted, time: .shortened, locale: locale, calendar: calendar,
        timeZone: calendar.timeZone))
  }

  /// A day with its time: `today, 7:58`, `21 Dec, 9:12`.
  static func moment(_ moment: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
    "\(day(moment, now: now, calendar: calendar)), "
      + timeOfDay(moment, calendar: calendar, locale: locale)
  }

  /// From when to when: `today 10:50–10:55`, `yesterday 23:58 – today 0:03`.
  public static func period(
    _ period: DateInterval, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    // What ends at midnight belongs to the day that is over then.
    let lastMoment = max(period.start, period.end.addingTimeInterval(-1))
    let (firstDay, lastDay) = (
      day(period.start, now: now, calendar: calendar), day(lastMoment, now: now, calendar: calendar)
    )
    let start = timeOfDay(period.start, calendar: calendar, locale: locale)
    let end = timeOfDay(period.end, calendar: calendar, locale: locale)
    return firstDay == lastDay
      ? "\(firstDay) \(start)–\(end)" : "\(firstDay) \(start) – \(lastDay) \(end)"
  }
}

extension ProgramReport {
  /// The CPU time of everything in the list, and which time that is about: "412h 3m of CPU time
  /// from … to …." Nil when nothing is known.
  public var summary: String? {
    guard let period else { return nil }
    let moments = [period.start, period.end].map {
      $0.formatted(date: .abbreviated, time: .shortened)
    }
    return "\(Format.cpuTime(cpuSeconds)) of CPU time from \(moments[0]) to \(moments[1])."
  }
}
