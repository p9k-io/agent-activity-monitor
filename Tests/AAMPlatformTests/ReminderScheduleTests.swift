import AAMCore
import AAMPlatform
import Foundation
import Testing

/// That a reminder comes once when it is due, and that this outlasts the app.
final class ReminderScheduleTests {
  private let suite = "aam-tests-\(UUID().uuidString)"
  private let defaults: UserDefaults
  /// 9 o'clock on a day somewhere, and a reminder that is due then.
  private let nine: Date
  private let calendar: Calendar
  private let settings = ReminderSettings(isOn: true, frequency: .daily, hour: 9)

  init() throws {
    defaults = try #require(UserDefaults(suiteName: suite))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
    self.calendar = calendar
    nine = try #require(
      calendar.date(from: DateComponents(year: 2030, month: 5, day: 7, hour: 9)))
  }

  deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

  /// The schedule as the app has it after it was started again.
  private var schedule: ReminderSchedule { ReminderSchedule(in: defaults, calendar: calendar) }

  /// So many leftovers that hold 100 MB each.
  private func leftovers(_ count: Int32) -> [StaleFinding] {
    (0..<count).map { number in
      StaleFinding(
        kind: .ownerlessLeftover, reason: .orphan(formerSession: nil, since: nil), title: "worker",
        project: nil, session: nil, processes: [.init(pid: 200 + number, startedAt: nine - 7200)],
        memoryBytes: 100 << 20)
    }
  }

  private func isTime(_ minutes: Double, canNotify: Bool? = true) -> Bool {
    schedule.isTime(settings, canNotify: canNotify, now: nine + minutes * 60)
  }

  @Test func `it comes once when it is due, and again the next day`() throws {
    #expect(!isTime(-1))
    #expect(isTime(1))

    let message = try #require(schedule.remind(of: leftovers(5), now: nine + 60))

    #expect(message.title == "5 things can go")
    #expect(message.text == "They hold 500 MB.")
    #expect(!isTime(1.1))
    #expect(!isTime(600))
    #expect(isTime(24 * 60 + 1))
  }

  /// Otherwise every look of that day would have to find out what can go.
  @Test func `when there is too little to say it does not ask again that day`() {
    #expect(schedule.remind(of: leftovers(1), now: nine + 60) == nil)

    #expect(!isTime(2))
    #expect(isTime(24 * 60 + 1))
  }

  @Test func `it waits until the look has found out what can go`() {
    #expect(schedule.remind(of: nil, now: nine + 60) == nil)

    #expect(isTime(2))
  }

  /// Nobody would see it, and it would be gone for that day.
  @Test func `it waits until macOS lets notifications through`() {
    #expect(!isTime(1, canNotify: false))
    #expect(!isTime(2, canNotify: nil))

    #expect(isTime(3))
  }

  @Test func `it never comes when nobody has asked for it`() {
    let off = ReminderSettings(isOn: false, frequency: .daily, hour: 9)

    #expect(!schedule.isTime(off, canNotify: true, now: nine + 60))
  }
}
