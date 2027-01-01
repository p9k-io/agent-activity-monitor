import AAMCore
import Foundation
import Testing

/// When a person is reminded that something can go, and what they are told.
struct CleanupReminderTests {
  let reminder = CleanupReminder()

  static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Prague") ?? .gmt
    return calendar
  }()

  /// A time in January 2027, whose 4th day is a Monday, unless another month is given.
  static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 1) -> Date {
    calendar.date(
      from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))
      ?? .distantPast
  }

  func isTime(
    _ settings: ReminderSettings, last: Date?, now: Date
  ) -> Bool {
    reminder.due(settings, lastSentAt: last, now: now, calendar: Self.calendar) != nil
  }

  // MARK: What a person has chosen

  @Test func `nobody is reminded until they ask for it`() {
    let settings = ReminderSettings()

    #expect(!settings.isOn)
    #expect(settings.frequency == .daily)
    #expect(settings.hour == 9)
    #expect(!isTime(settings, last: nil, now: Self.at(4, 9)))
    #expect(!isTime(settings, last: Self.at(1, 9), now: Self.at(4, 9)))
  }

  @Test func `what another version did not write has its default`() throws {
    let settings = ReminderSettings(isOn: true, frequency: .everyMonday, hour: 17)
    let written = try JSONEncoder().encode(settings)

    #expect(try JSONDecoder().decode(ReminderSettings.self, from: written) == settings)
    #expect(
      try JSONDecoder().decode(ReminderSettings.self, from: Data(#"{"isOn": true}"#.utf8))
        == ReminderSettings(isOn: true))
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(
        ReminderSettings.self, from: Data(#"{"isOn": true, "frequency": "hourly"}"#.utf8))
    }
  }

  // MARK: When it is time

  @Test func `a reminder comes every day at the hour that was chosen`() {
    let settings = ReminderSettings(isOn: true, hour: 17)

    #expect(!isTime(settings, last: Self.at(5, 17), now: Self.at(6, 16, 59)))
    #expect(isTime(settings, last: Self.at(5, 17), now: Self.at(6, 17)))
    #expect(!isTime(settings, last: Self.at(6, 17), now: Self.at(6, 17, 1)))
  }

  /// The Mac slept from the evening before until twenty past eleven, or for a week.
  @Test(arguments: [5, 1])
  func `after a sleep over that hour it comes once`(day: Int) {
    let settings = ReminderSettings(isOn: true)
    let woken = Self.at(6, 11, 20)

    #expect(isTime(settings, last: Self.at(day, 9), now: woken))
    #expect(!isTime(settings, last: woken, now: woken + 10))
    #expect(!isTime(settings, last: woken, now: Self.at(7, 8, 59)))
    #expect(isTime(settings, last: woken, now: Self.at(7, 9)))
  }

  @Test func `one for every Monday waits for Monday, and comes later when nobody was there`() {
    let settings = ReminderSettings(isOn: true, frequency: .everyMonday)
    let last = Self.at(4, 9)

    #expect(!isTime(settings, last: last, now: Self.at(5, 9)))
    #expect(!isTime(settings, last: last, now: Self.at(10, 23)))
    #expect(!isTime(settings, last: last, now: Self.at(11, 8, 59)))
    #expect(isTime(settings, last: last, now: Self.at(11, 9)))
    #expect(isTime(settings, last: last, now: Self.at(13, 14)))
    #expect(!isTime(settings, last: Self.at(13, 14), now: Self.at(17, 9)))
    #expect(isTime(settings, last: Self.at(13, 14), now: Self.at(18, 9)))
  }

  /// Who has been told something already that day is to be asked about that day, not about today.
  @Test func `one that comes late says when it was due`() {
    func due(_ settings: ReminderSettings, last: Date?, now: Date) -> Date? {
      reminder.due(settings, lastSentAt: last, now: now, calendar: Self.calendar)
    }
    let daily = ReminderSettings(isOn: true, hour: 17)
    let everyMonday = ReminderSettings(isOn: true, frequency: .everyMonday)

    #expect(due(daily, last: Self.at(5, 17), now: Self.at(6, 17, 1)) == Self.at(6, 17))
    #expect(due(daily, last: Self.at(5, 17), now: Self.at(7, 7, 30)) == Self.at(6, 17))
    #expect(due(daily, last: nil, now: Self.at(6, 23)) == Self.at(6, 17))
    #expect(due(everyMonday, last: Self.at(4, 9), now: Self.at(13, 14)) == Self.at(11, 9))
  }

  /// Whoever opens their Mac on a Monday morning would get two of them within the hour otherwise:
  /// the one of a day on which it slept, and the one of today.
  @Test(arguments: [
    (ReminderSettings(isOn: true), 15), (ReminderSettings(isOn: true, frequency: .everyMonday), 4),
  ])
  func `one that was missed does not come shortly before the next one`(
    settings: ReminderSettings, last: Int
  ) {
    let last = Self.at(last, 9)

    #expect(isTime(settings, last: last, now: Self.at(18, 5, 59)))
    #expect(!isTime(settings, last: last, now: Self.at(18, 6)))
    #expect(!isTime(settings, last: last, now: Self.at(18, 8, 59)))
    #expect(isTime(settings, last: last, now: Self.at(18, 9)))
  }

  /// The Mac is closed every day before the hour that was chosen.
  @Test func `whoever is never there at that hour gets it the next morning`() {
    let settings = ReminderSettings(isOn: true, hour: 17)

    #expect(isTime(settings, last: Self.at(5, 8), now: Self.at(6, 8)))
    #expect(!isTime(settings, last: Self.at(6, 8), now: Self.at(6, 16, 30)))
    #expect(isTime(settings, last: Self.at(6, 8), now: Self.at(7, 8)))
  }

  /// What was due before a person has switched it on is not made up for.
  @Test func `the first one is due on a day on which it comes, from that hour on`() {
    let daily = ReminderSettings(isOn: true)
    let everyMonday = ReminderSettings(isOn: true, frequency: .everyMonday)

    #expect(!isTime(daily, last: nil, now: Self.at(6, 8, 59)))
    #expect(isTime(daily, last: nil, now: Self.at(6, 9)))
    #expect(isTime(daily, last: nil, now: Self.at(6, 23)))
    #expect(!isTime(everyMonday, last: nil, now: Self.at(6, 9)))
    #expect(isTime(everyMonday, last: nil, now: Self.at(11, 10)))
  }

  /// Somebody has set the clock a year ahead, and back again.
  @Test func `one that seems to come from the future is no reason to wait for that`() {
    let settings = ReminderSettings(isOn: true)

    #expect(isTime(settings, last: Self.at(6, 9, month: 12), now: Self.at(6, 9)))
    #expect(!isTime(settings, last: Self.at(6, 9, month: 12), now: Self.at(6, 8)))
  }

  /// On 28 March the clock goes from two to three, and on 31 October from three back to two.
  @Test func `a day on which the clock is changed has one like any other`() {
    let settings = ReminderSettings(isOn: true, hour: 2)
    let march = Self.at(27, 2, month: 3)
    let october = Self.at(30, 2, month: 10)
    let firstTwo = Self.at(31, 1, month: 10) + 3600

    #expect(!isTime(settings, last: march, now: Self.at(28, 1, 59, month: 3)))
    #expect(isTime(settings, last: march, now: Self.at(28, 3, month: 3)))
    #expect(!isTime(settings, last: Self.at(28, 3, month: 3), now: Self.at(28, 4, month: 3)))
    #expect(isTime(settings, last: october, now: firstTwo))
    #expect(!isTime(settings, last: firstTwo, now: firstTwo + 3600))
    #expect(!isTime(settings, last: firstTwo, now: firstTwo + 7200))
  }

  /// A file can hold any number.
  @Test(arguments: [(-3, 0), (24, 23), (Int.max, 23)])
  func `an hour no day has is the nearest one`(chosen: Int, hour: Int) {
    let settings = ReminderSettings(isOn: true, hour: chosen)
    let due = Self.at(6, hour)

    #expect(!isTime(settings, last: Self.at(5, hour, 30), now: due - 1))
    #expect(isTime(settings, last: Self.at(5, hour, 30), now: due))
  }

  // MARK: What it says

  static func findings(_ count: Int, holding megabytes: UInt64) -> [StaleFinding] {
    (0..<count).map { number in
      StaleFinding(
        kind: .ownerlessLeftover, reason: .orphan(formerSession: nil, since: nil),
        title: "tool-\(number)", project: nil, session: nil,
        processes: [.init(pid: Int32(number), startedAt: epoch)],
        memoryBytes: number == 0 ? megabytes << 20 : 0)
    }
  }

  static let texts: [(count: Int, megabytes: UInt64, title: String, text: String?)] = [
    (0, 0, "0 things can go", nil),
    (4, 499, "4 things can go", nil),
    (5, 499, "5 things can go", "They hold 499 MB."),
    (1, 500, "1 thing can go", "It holds 500 MB."),
    (12, 4096, "12 things can go", "They hold 4 GB."),
  ]

  @Test(arguments: texts)
  func `a reminder is worth it for five things or half a gigabyte`(
    count: Int, megabytes: UInt64, title: String, text: String?
  ) {
    let canGo = Self.findings(count, holding: megabytes)

    #expect(reminder.title(for: canGo) == title)
    #expect(reminder.text(for: canGo) == text)
  }
}
