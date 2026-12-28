import AAMCore
import Foundation
import Testing

/// When something was, in the words every part of the app shares.
struct MomentWordingTests {
  static let british = Locale(identifier: "en_GB")
  static let american = Locale(identifier: "en_US")

  static func calendar(in zone: String = "Europe/Prague") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
    return calendar
  }

  static func moment(_ day: Int, _ month: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
    try #require(
      calendar().date(
        from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
  }

  // MARK: The day

  @Test(arguments: [
    (28, 0, 0, "today"), (28, 23, 59, "today"), (27, 23, 59, "yesterday"), (27, 0, 0, "yesterday"),
    (26, 23, 59, "26 Dec"), (1, 9, 12, "1 Dec"),
    // The clock was set back since.
    (29, 9, 12, "29 Dec"),
  ])
  func `a day has a word of its own as long as everybody knows which one is meant`(
    day: Int, hour: Int, minute: Int, expected: String
  ) throws {
    let now = try Self.moment(28, 12, 13, 20)

    #expect(
      Format.day(try Self.moment(day, 12, hour, minute), now: now, calendar: Self.calendar())
        == expected)
  }

  @Test func `yesterday is the day before, also when it had only 23 hours`() throws {
    // The clock went forward in the night to 29 March, so 24 hours before this it was the 28th.
    let now = try Self.moment(30, 3, 0, 30)

    #expect(
      Format.day(try Self.moment(29, 3, 12), now: now, calendar: Self.calendar()) == "yesterday")
    #expect(
      Format.day(try Self.moment(28, 3, 23, 45), now: now, calendar: Self.calendar()) == "28 Mar")
  }

  @Test func `where a person is decides which day it is`() throws {
    let (evening, night) = (try Self.moment(27, 12, 23, 50), try Self.moment(28, 12, 0, 10))

    #expect(Format.day(evening, now: night, calendar: Self.calendar()) == "yesterday")
    #expect(
      Format.day(evening, now: night, calendar: Self.calendar(in: "America/New_York")) == "today")
  }

  // MARK: The time of day

  @Test func `the clock follows the region of the person`() throws {
    let times = [
      try Self.moment(28, 12, 0), try Self.moment(28, 12, 7, 58), try Self.moment(28, 12, 17, 5),
    ]

    func texts(_ locale: Locale) -> [String] {
      times.map { Format.timeOfDay($0, calendar: Self.calendar(), locale: locale) }
    }
    #expect(texts(Self.british) == ["0:00", "7:58", "17:05"])
    #expect(
      texts(Self.american) == ["12:00\u{202F}AM", "7:58\u{202F}AM", "5:05\u{202F}PM"])
  }

  // MARK: From when to when

  /// From and to, in minutes since the midnight in which 28 December began.
  static let periods: [(start: Double, end: Double, text: String)] = [
    (650, 655, "today 10:50–10:55"), (-900, -720, "yesterday 9:00–12:00"),
    (-9480, -9420, "21 Dec 10:00–11:00"),
    // It lies on both sides of a midnight.
    (-2, 3, "yesterday 23:58 – today 0:03"), (-1442, -1437, "26 Dec 23:58 – yesterday 0:03"),
    // What ends at midnight is not about the day that begins then.
    (-180, 0, "yesterday 21:00–0:00"), (0, 180, "today 0:00–3:00"),
  ]

  @Test(arguments: periods)
  func `a period tells its day once, and both when it lies in two`(
    start: Double, end: Double, expected: String
  ) throws {
    let midnight = try Self.moment(28, 12, 0)
    let period = DateInterval(
      start: midnight.addingTimeInterval(start * 60), end: midnight.addingTimeInterval(end * 60))

    #expect(
      Format.period(
        period, now: try Self.moment(28, 12, 13, 20), calendar: Self.calendar(),
        locale: Self.british) == expected)
  }

  // MARK: What a list of programs is about

  @Test func `the sum of all programs says from when to when it is`() {
    let period = DateInterval(start: epoch.addingTimeInterval(-7200), end: epoch)
    let moments = [period.start, period.end].map {
      $0.formatted(date: .abbreviated, time: .shortened)
    }
    let programs = [("vitest", 7500.0), (ProgramTotal.untraced, 90)].map { program, seconds in
      ProgramTotal(
        program: program, cpuSeconds: seconds, peakMemoryBytes: 0, bytesRead: 0, bytesWritten: 0)
    }

    #expect(
      ProgramReport(period: period, programs: programs).summary
        == "2h 6m of CPU time from \(moments[0]) to \(moments[1]).")
    #expect(ProgramReport(period: nil, programs: []).summary == nil)
  }
}
