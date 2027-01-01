import AAMCore
import AAMPlatform
import Foundation
import Testing

/// That a reminder comes once when it is due, and that this outlasts the app.
final class ReminderScheduleTests {
  private let scratch: TemporaryDirectory
  private let defaults: UserDefaults
  /// 9 o'clock on a day somewhere, and a reminder that is due then.
  private let nine: Date
  private let calendar: Calendar
  private let settings = ReminderSettings(isOn: true, frequency: .daily, hour: 9)

  init() throws {
    scratch = try TemporaryDirectory()
    defaults = try scratch.defaults()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
    self.calendar = calendar
    nine = try #require(
      calendar.date(from: DateComponents(year: 2030, month: 5, day: 7, hour: 9)))
  }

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

  /// What the latest look has known of launchd.
  private static let launch = LaunchState(readAt: Date(timeIntervalSince1970: 0))

  /// - Parameters:
  ///   - minutes: Since 9 o'clock.
  ///   - other: What the person has chosen instead.
  private func isTime(
    _ minutes: Double, for other: ReminderSettings? = nil, canNotify: Bool? = true,
    launch: LaunchState? = launch
  ) -> Bool {
    schedule.isTime(
      other ?? settings, canNotify: canNotify, launch: launch, now: nine + minutes * 60)
  }

  /// A person changes what they have chosen, so many minutes after 9 o'clock.
  private func choose(
    _ new: ReminderSettings, insteadOf old: ReminderSettings, at minutes: Double
  ) {
    schedule.didChoose(new, insteadOf: old, now: nine + minutes * 60)
  }

  @Test func `it comes once when it is due, and again the next day`() throws {
    #expect(!isTime(-1))
    #expect(isTime(1))

    let message = try #require(schedule.remind(of: leftovers(5), for: settings, now: nine + 60))

    #expect(message.title == "5 things can go")
    #expect(message.text == "They hold 500 MB.")
    #expect(!isTime(1.1))
    #expect(!isTime(600))
    #expect(isTime(24 * 60 + 1))
  }

  /// In May Lisbon is an hour ahead of GMT. Even midnight can come twice on the same Monday.
  @Test(arguments: ReminderSettings.Frequency.allCases, [0, 9])
  func `travelling west does not bring the same reminder twice`(
    frequency: ReminderSettings.Frequency, hour: Int
  ) throws {
    let chosen = ReminderSettings(isOn: true, frequency: frequency, hour: hour)
    let monday = try #require(
      calendar.date(from: DateComponents(year: 2030, month: 5, day: 13, hour: hour)))
    #expect(schedule.isTime(chosen, canNotify: true, launch: Self.launch, now: monday))
    #expect(schedule.remind(of: leftovers(5), for: chosen, now: monday) != nil)

    var west = calendar
    west.timeZone = .gmt
    let restarted = ReminderSchedule(in: defaults, calendar: west)
    func due(_ date: Date) -> Bool {
      restarted.isTime(chosen, canNotify: true, launch: Self.launch, now: date)
    }
    let repeated = monday + 3600
    #expect(!due(repeated + 3600))
    let next = repeated + (frequency == .daily ? 1 : 7) * 86400
    #expect(!due(next - 1))
    #expect(due(next))
  }

  @Test(arguments: ReminderSettings.Frequency.allCases, [1, 5])
  func `moving the hour after midnight keeps the day on which the reminder was due`(
    frequency: ReminderSettings.Frequency, count: Int32
  ) throws {
    let midnight = try #require(
      calendar.date(from: DateComponents(year: 2030, month: 5, day: 13)))
    let old = ReminderSettings(isOn: true, frequency: frequency, hour: 0)
    let later = ReminderSettings(isOn: true, frequency: frequency, hour: 17)
    try #require(schedule.isTime(old, canNotify: true, launch: Self.launch, now: midnight))
    let message = schedule.remind(of: leftovers(count), for: old, now: midnight)
    #expect((message != nil) == (count == 5))
    schedule.didChoose(later, insteadOf: old, now: midnight + 300)

    var west = calendar
    west.timeZone = .gmt
    let restarted = ReminderSchedule(in: defaults, calendar: west)
    let monday = midnight + 18 * 3600
    func due(_ date: Date) -> Bool {
      restarted.isTime(later, canNotify: true, launch: Self.launch, now: date)
    }
    #expect(due(monday) == (count == 1))
    #expect(due(monday + 8 * 3600) == (count == 1))
    #expect(due(monday + (frequency == .daily ? 1 : 7) * 86400))
  }

  /// Monday midnight in Auckland is still Sunday morning in Honolulu. Even if there was no
  /// reminder on Sunday, going west does not turn the schedule back to before Monday.
  @Test(arguments: [true, false])
  func `moving the hour after crossing the date line keeps both days past`(
    remindedOnSunday: Bool
  ) throws {
    var east = calendar
    east.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
    var west = calendar
    west.timeZone = try #require(TimeZone(identifier: "Pacific/Honolulu"))
    let first = ReminderSchedule(in: defaults, calendar: east)
    let midnight = ReminderSettings(isOn: true, hour: 0)
    let monday = try #require(east.date(from: DateComponents(year: 2027, month: 1, day: 18)))
    if remindedOnSunday {
      _ = first.remind(of: leftovers(5), for: midnight, now: monday - 86400)
    }
    _ = first.remind(of: leftovers(5), for: midnight, now: monday)

    var restarted: ReminderSchedule { ReminderSchedule(in: defaults, calendar: west) }
    let five = ReminderSettings(isOn: true, hour: 17)
    let six = ReminderSettings(isOn: true, hour: 18)
    let sunday = try #require(
      west.date(from: DateComponents(year: 2027, month: 1, day: 17, hour: 17)))
    restarted.didChoose(five, insteadOf: midnight, now: sunday - 5 * 3600)
    #expect(!restarted.isTime(five, canNotify: true, launch: Self.launch, now: sunday))
    restarted.didChoose(six, insteadOf: five, now: sunday + 60)
    func due(_ date: Date) -> Bool {
      restarted.isTime(six, canNotify: true, launch: Self.launch, now: date)
    }
    let tuesday = sunday + 2 * 86400 + 3600
    #expect(!due(sunday + 3600))
    #expect(!due(tuesday - 86400))
    #expect(!due(tuesday - 1))
    #expect(due(tuesday))
  }

  /// Tuesday morning in Auckland is still Monday in Honolulu. A quiet Tuesday leaves the
  /// person free to choose a later hour for Tuesday, but not a second one for Monday.
  @Test(
    arguments: ReminderSettings.Frequency.allCases,
    [(false, false), (true, false), (false, true), (true, true)])
  func `a quiet check keeps the day of the last message across the date line`(
    frequency: ReminderSettings.Frequency, delivery: (late: Bool, legacy: Bool)
  ) throws {
    var east = calendar
    east.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
    var west = calendar
    west.timeZone = try #require(TimeZone(identifier: "Pacific/Honolulu"))
    let old = ReminderSettings(isOn: true, hour: delivery.late ? 9 : 0)
    let monday = try #require(
      east.date(from: DateComponents(year: 2027, month: 1, day: 18, hour: old.hour)))
    let first = ReminderSchedule(in: defaults, calendar: east)
    first.didChoose(old, insteadOf: ReminderSettings(), now: monday - 60)
    let shown = delivery.late ? monday + 15 * 3600 + 300 : monday
    try #require(first.isTime(old, canNotify: true, launch: Self.launch, now: shown))
    try #require(first.remind(of: leftovers(5), for: old, now: shown) != nil)
    var utc = calendar
    utc.timeZone = .gmt
    let day = try #require(utc.date(from: DateComponents(year: 2027, month: 1, day: 18)))
    #expect(defaults.object(forKey: "lastReminderScheduledLocalDay") as? Date == day)
    if delivery.legacy { defaults.removeObject(forKey: "lastReminderScheduledLocalDay") }
    let tuesday = monday + 86400
    try #require(first.isTime(old, canNotify: true, launch: Self.launch, now: tuesday))
    #expect(first.remind(of: leftovers(1), for: old, now: tuesday) == nil)

    var restarted: ReminderSchedule { ReminderSchedule(in: defaults, calendar: west) }
    let interim = ReminderSettings(isOn: true, hour: 22)
    let new = ReminderSettings(isOn: true, frequency: frequency, hour: 23)
    restarted.didChoose(interim, insteadOf: old, now: tuesday + 11 * 3600)
    restarted.didChoose(new, insteadOf: interim, now: tuesday + 11 * 3600 + 60)
    let repeated = try #require(
      west.date(from: DateComponents(year: 2027, month: 1, day: 18, hour: 23)))
    let next = repeated + (frequency == .daily ? 1 : 7) * 86400
    func due(_ date: Date) -> Bool {
      restarted.isTime(new, canNotify: true, launch: Self.launch, now: date)
    }
    #expect(!due(repeated))
    #expect(!due(next - 1))
    #expect(due(next))
  }

  @Test(arguments: [true, false])
  func `a clock reset releases a future reminder even after another change of hour`(
    changedBeforeReset: Bool
  ) {
    let future = nine + 365 * 86400
    _ = schedule.remind(of: leftovers(5), for: settings, now: future)
    let ten = ReminderSettings(isOn: true, hour: 10)
    if changedBeforeReset {
      schedule.didChoose(ten, insteadOf: settings, now: future + 60)
    }
    let later = ReminderSettings(isOn: true, hour: 17)
    choose(later, insteadOf: changedBeforeReset ? ten : settings, at: 5)
    #expect(isTime(8 * 60, for: later))
  }

  @Test func `a reminder made up after midnight leaves the new hour free that day`() {
    choose(settings, insteadOf: ReminderSettings(), at: -60)
    #expect(isTime(15.5 * 60))
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine + 15.5 * 3600)
    let later = ReminderSettings(isOn: true, hour: 17)
    choose(later, insteadOf: settings, at: 16 * 60)
    #expect(!isTime(32 * 60 - 1, for: later))
    #expect(isTime(32 * 60, for: later))
  }

  @Test func `travelling east before changing the hour leaves the next day free`() {
    var west = calendar
    west.timeZone = .gmt
    let first = ReminderSchedule(in: defaults, calendar: west)
    let eleven = ReminderSettings(isOn: true, hour: 23)
    let at = nine + 15 * 3600
    #expect(first.isTime(eleven, canNotify: true, launch: Self.launch, now: at))
    _ = first.remind(of: leftovers(5), for: eleven, now: at)
    let off = ReminderSettings()
    schedule.didChoose(off, insteadOf: eleven, now: at + 60)
    #expect(!isTime(24 * 60, for: off))
    schedule.didChoose(settings, insteadOf: off, now: at + 120)
    #expect(isTime(24 * 60))
  }

  @Test func `an older schedule still remembers a move made after a reminder`() {
    defaults.set(nine, forKey: "lastReminderShownAt")
    defaults.set(nine + 300, forKey: "lastReminderAt")
    let later = ReminderSettings(isOn: true, hour: 17)
    #expect(!isTime(8 * 60, for: later))
    #expect(isTime(32 * 60, for: later))
  }

  /// Otherwise every look of that day would have to find out what can go.
  @Test func `when there is too little to say it does not ask again that day`() {
    #expect(schedule.remind(of: leftovers(1), for: settings, now: nine + 60) == nil)

    #expect(!isTime(2))
    #expect(isTime(24 * 60 + 1))
  }

  @Test func `it waits until the look has found out what can go`() {
    #expect(schedule.remind(of: nil, for: settings, now: nine + 60) == nil)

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

    #expect(!isTime(1, for: off))
  }

  /// Without that nothing can go. It would find nothing to say, and it would be gone for that day.
  @Test func `it waits until a look has heard from launchd`() {
    #expect(!isTime(1, launch: nil))

    #expect(isTime(2))
  }

  // MARK: From when on it counts

  /// They have asked for one at 9 o'clock every day, and not for one now.
  @Test func `one that is switched on after its hour comes the next day`() {
    choose(settings, insteadOf: ReminderSettings(isOn: false, hour: 9), at: 6 * 60)

    #expect(!isTime(6 * 60 + 1))
    #expect(!isTime(14 * 60))
    #expect(isTime(24 * 60))
  }

  @Test func `one that is switched on before its hour comes the same day`() {
    choose(settings, insteadOf: ReminderSettings(isOn: false, hour: 9), at: -1)

    #expect(!isTime(-0.5))
    #expect(isTime(0))
  }

  @Test func `another hour brings no second one on the same day`() {
    let ten = ReminderSettings(isOn: true, hour: 10)
    choose(settings, insteadOf: ReminderSettings(), at: -60)
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine)

    choose(ten, insteadOf: settings, at: 5 * 60)

    #expect(!isTime(5 * 60 + 1, for: ten))
    #expect(!isTime(24 * 60 + 59, for: ten))
    #expect(isTime(25 * 60, for: ten))
  }

  @Test func `an hour that is moved to later brings no second one on the same day either`() {
    let five = ReminderSettings(isOn: true, hour: 17)
    let six = ReminderSettings(isOn: true, hour: 18)
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine)

    choose(five, insteadOf: settings, at: 5)
    #expect(!isTime(8 * 60, for: five))
    choose(six, insteadOf: five, at: 8 * 60 + 5)
    #expect(!isTime(9 * 60, for: six))

    #expect(!isTime((24 + 9) * 60 - 1, for: six))
    #expect(isTime((24 + 9) * 60, for: six))
  }

  /// They were told nothing that day, so the one they have moved is the first.
  @Test func `one that had too little to say does not count`() {
    let five = ReminderSettings(isOn: true, hour: 17)
    #expect(schedule.remind(of: leftovers(1), for: settings, now: nine) == nil)

    choose(five, insteadOf: settings, at: 5)

    #expect(isTime(8 * 60, for: five))
  }

  /// The Mac slept all day and woke up after midnight. Nobody has moved anything.
  @Test func `one that comes late does not take the place of the next one`() {
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine - 24 * 3600)
    #expect(isTime(15.5 * 60))
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine + 15.5 * 3600)

    #expect(!isTime(15.6 * 60))
    #expect(isTime(24 * 60))
  }

  /// None has come yet, although the hour they had chosen first was over.
  @Test func `an hour that is moved before any has come holds the same day`() {
    let five = ReminderSettings(isOn: true, hour: 17)
    choose(settings, insteadOf: ReminderSettings(isOn: false, hour: 9), at: 60)

    choose(five, insteadOf: settings, at: 65)

    #expect(!isTime(66, for: five))
    #expect(isTime(8 * 60, for: five))
  }

  /// That day was a Tuesday, and the last one of a week would have been due the day before.
  @Test func `how often it comes counts from that moment as well`() {
    let mondays = ReminderSettings(isOn: true, frequency: .everyMonday, hour: 9)
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine - 2 * 24 * 3600)

    choose(mondays, insteadOf: settings, at: 5 * 60)

    #expect(!isTime(5 * 60 + 1, for: mondays))
    #expect(isTime(6 * 24 * 60, for: mondays))
  }

  /// Every change of the settings gets here, and most are about something else.
  @Test func `what has nothing to do with the reminder does not put it off`() {
    choose(settings, insteadOf: settings, at: 1)

    #expect(isTime(2))
  }

  /// The Mac has slept, or the app did not run.
  @Test func `one that was missed since it was chosen still comes`() {
    choose(settings, insteadOf: ReminderSettings(), at: -60)

    #expect(isTime(5 * 60))
  }

  /// The person is asked for permission right after they have switched it on, and takes their time.
  @Test func `one that had to wait for macOS comes when notifications are let through`() {
    choose(settings, insteadOf: ReminderSettings(), at: -10)

    #expect(!isTime(1, canNotify: nil))
    #expect(!isTime(20, canNotify: false))
    #expect(isTime(30))
  }

  // MARK: Another hour on a day on which one has come

  /// When the next one comes on a Mac that never sleeps, in hours after 9 o'clock. It is asked every
  /// quarter of an hour.
  private func next(_ settings: ReminderSettings, after minutes: Double) -> Double? {
    let first = (minutes / 15).rounded(.up) * 15
    return stride(from: first, through: first + 8 * 24 * 60, by: 15)
      .first { isTime($0, for: settings) }.map { $0 / 60 }
  }

  /// A person is reminded at nine and chooses each of these hours after that. The one of the last of
  /// them was due on that day as well, so it is seen to, however late anybody looks.
  @Test(
    arguments: [
      ([(10, 5)], 25), ([(17, 5)], 32), ([(23, 5)], 38), ([(8, 5)], 23),
      // Twice on one day, also when the first of the two hours is over by then.
      ([(12, 5), (17, 10)], 32), ([(12, 5), (17, 3 * 60 + 5)], 32), ([(17, 5), (12, 10)], 27),
      ([(8, 5), (17, 10)], 32), ([(17, 5), (9, 10)], 24),
      // The next day begins at midnight.
      ([(0, 5)], 15), ([(0, 5), (17, 10)], 32),
    ] as [([(hour: Int, minutes: Double)], Double)])
  func `another hour holds from the next day on, and until then none comes`(
    choices: [(hour: Int, minutes: Double)], expected: Double
  ) {
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine)

    var chosen = settings
    for choice in choices {
      let new = ReminderSettings(isOn: true, hour: choice.hour)
      choose(new, insteadOf: chosen, at: choice.minutes)
      chosen = new
    }

    #expect(next(chosen, after: choices.last?.minutes ?? 0) == expected)
  }

  @Test func `one that has come at midnight counts for the day that begins then`() {
    let midnight = ReminderSettings(isOn: true, hour: 0)
    let five = ReminderSettings(isOn: true, hour: 17)
    _ = schedule.remind(of: leftovers(5), for: midnight, now: nine - 9 * 3600)

    choose(five, insteadOf: midnight, at: -60)

    #expect(next(five, after: -60) == 32)
  }

  /// The next one that comes, in days and hours after the one of a Monday at nine. That is a day on
  /// which both a daily one and one for every Monday are due.
  @Test(
    arguments: [
      ([(.everyMonday, 17)], 7, 8), ([(.everyMonday, 17), (.daily, 17)], 1, 8),
      ([(.everyMonday, 9), (.daily, 9)], 1, 0),
      ([(.everyMonday, 17), (.daily, 17), (.everyMonday, 12)], 7, 3),
    ] as [([(often: ReminderSettings.Frequency, hour: Int)], Double, Double)])
  func `how often it comes can be changed on a Monday, and back again`(
    choices: [(often: ReminderSettings.Frequency, hour: Int)], days: Double, hours: Double
  ) {
    let monday = 6 * 24 * 60.0
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine + monday * 60)

    var (chosen, minutes) = (settings, monday)
    for choice in choices {
      let new = ReminderSettings(isOn: true, frequency: choice.often, hour: choice.hour)
      minutes += 5
      choose(new, insteadOf: chosen, at: minutes)
      chosen = new
    }

    #expect(next(chosen, after: minutes) == monday / 60 + days * 24 + hours)
  }

  /// The lid is closed at four, before the hour that was chosen that morning, and opened at half past
  /// seven.
  @Test func `a Mac that slept over the new hour does not make up for it in the morning`() {
    let five = ReminderSettings(isOn: true, hour: 17)
    _ = schedule.remind(of: leftovers(5), for: settings, now: nine)
    choose(five, insteadOf: settings, at: 5)

    #expect(!isTime(22.5 * 60, for: five))
    #expect(isTime(32 * 60, for: five))
    // It slept for a day longer, and that day had one of its own.
    #expect(isTime(46.5 * 60, for: five))
  }

  /// That day they have heard of nothing yet, so the later one is made up for like any other.
  @Test func `one that had too little to say holds back no later one, not even after a sleep`() {
    let five = ReminderSettings(isOn: true, hour: 17)
    #expect(schedule.remind(of: leftovers(1), for: settings, now: nine) == nil)

    choose(five, insteadOf: settings, at: 5)

    #expect(next(five, after: 5) == 8)
    #expect(isTime(22.5 * 60, for: five))
  }
}
