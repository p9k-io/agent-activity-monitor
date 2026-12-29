import AAMCore
import Foundation
import Testing

/// What stands at the switches of the Cleanup rules, in the section Cleanup and in Settings.
struct CleanupRuleWordingTests {
  typealias Scene = VerdictScene
  typealias Moments = MomentWordingTests

  static let megabyte: UInt64 = 1 << 20

  // MARK: The switches

  @Test func `a switch says what its rule takes`() {
    #expect(CleanupRule.leftovers.title == "Leftovers of ended Sessions, idle for")
    #expect(CleanupRule.idleDevServers.title == "Dev servers, idle for")
  }

  @Test func `each rule has times of its own to choose from`() {
    func times(_ rule: CleanupRule) -> [String] {
      rule.times(with: CleanupRules()[after: rule]).map(Format.duration)
    }

    #expect(times(.leftovers) == ["15 min", "30 min", "1 h", "2 h"])
    #expect(times(.idleDevServers) == ["2 h", "4 h", "8 h", "12 h", "24 h"])
  }

  /// Another version of the app may offer other times. A menu without the one that holds would show
  /// none at all.
  @Test func `the time that holds is always among them`() {
    let times = CleanupRule.leftovers.times(with: .seconds(45 * 60))

    #expect(times.map(Format.duration) == ["15 min", "30 min", "45 min", "1 h", "2 h"])
    #expect(Format.duration(.seconds(90 * 60)) == "90 min")
  }

  @Test func `a rule is switched and timed without touching the other one`() {
    var rules = CleanupRules()

    rules[isOn: .leftovers] = true
    rules[after: .leftovers] = .seconds(3600)
    #expect(rules == CleanupRules(enabled: [.leftovers], leftoversAfter: .seconds(3600)))

    rules[isOn: .idleDevServers] = true
    rules[isOn: .leftovers] = false
    rules[after: .idleDevServers] = .seconds(7200)
    #expect(
      rules
        == CleanupRules(
          enabled: [.idleDevServers], leftoversAfter: .seconds(3600),
          devServersAfter: .seconds(7200)))
    #expect(rules[isOn: .idleDevServers])
    #expect(!rules[isOn: .leftovers])
  }

  /// Nobody should wait for something at the minute it could go at the earliest.
  @Test func `the help says that it can take longer, and why`() {
    #expect(
      CleanupRule.leftovers.timeHelp
        == "At least this long, counted from when the rule is switched on. What listens on a port "
        + "stays as long as a dev server does.")
    #expect(
      CleanupRule.idleDevServers.timeHelp
        == "At least this long, counted from when the rule is switched on. A server that does a "
        + "little by itself goes later, as one in Node does in its first hours.")
  }

  // MARK: Why none of them ends anything

  @Test func `a pause says why`() {
    #expect(
      AutomaticCleanup.Pause.notificationsOff.text
        == "Paused: notifications are off, so nothing would tell you what it did.")
    #expect(
      AutomaticCleanup.Pause.notificationsUnknown.text
        == "Paused: macOS does not say whether it shows notifications, so nothing may tell you "
        + "what it did.")
    #expect(
      AutomaticCleanup.Pause.dataUnavailable.text
        == "Paused: the app cannot open its data, so it would not know what you chose to keep.")
  }

  @Test func `only a rule that is on can be paused`() {
    let on = CleanupRules(enabled: [.leftovers])

    #expect(on.pause(canNotify: true, hasData: true) == nil)
    #expect(on.pause(canNotify: false, hasData: true) == .notificationsOff)
    #expect(on.pause(canNotify: true, hasData: false) == .dataUnavailable)
    // Without its data the app does nothing, whatever macOS shows.
    #expect(on.pause(canNotify: false, hasData: false) == .dataUnavailable)
    #expect(CleanupRules().pause(canNotify: false, hasData: false) == nil)
  }

  @Test func `until macOS has answered nobody says that notifications are off`() {
    let on = CleanupRules(enabled: [.leftovers])

    #expect(on.pause(canNotify: nil, hasData: true) == nil)
    #expect(on.pause(canNotify: nil, hasData: false) == .dataUnavailable)
  }

  @Test func `when macOS does not answer in time that is why nothing ends`() {
    let on = CleanupRules(enabled: [.leftovers])

    #expect(on.pause(canNotify: nil, isOverdue: true, hasData: true) == .notificationsUnknown)
    #expect(on.pause(canNotify: nil, isOverdue: true, hasData: false) == .dataUnavailable)
    #expect(CleanupRules().pause(canNotify: nil, isOverdue: true, hasData: true) == nil)
    // An answer that has come after all counts.
    #expect(on.pause(canNotify: true, isOverdue: true, hasData: true) == nil)
  }

  /// The app has opened its data when it was started, and cannot read them any more.
  @Test func `a pause that has begun meanwhile is told as well`() {
    let on = CleanupRules(enabled: [.leftovers])

    #expect(
      on.pause(canNotify: true, hasData: true, judged: .dataUnavailable) == .dataUnavailable)
    #expect(
      on.pause(canNotify: false, hasData: true, judged: .dataUnavailable) == .dataUnavailable)
    #expect(
      CleanupRules().pause(canNotify: true, hasData: true, judged: .dataUnavailable) == nil)
  }

  /// The person may have switched them on since that look.
  @Test func `whether notifications are off is up to what macOS has answered last`() {
    let on = CleanupRules(enabled: [.leftovers])

    #expect(on.pause(canNotify: true, hasData: true, judged: .notificationsOff) == nil)
    #expect(on.pause(canNotify: nil, hasData: true, judged: .notificationsOff) == nil)
  }

  // MARK: What a rule leaves

  /// Leftovers of a Session, each with so many megabytes, that have only just been seen.
  static func mac(_ megabytes: [(String, UInt64)]) -> WatchedMac {
    WatchedMac().with {
      $0.processes = megabytes.enumerated().map { place, one in
        .make(
          Int32(200 + 10 * place), path: "/opt/bin/\(one.0)", cwd: Scene.storefront,
          footprint: one.1 * megabyte, markers: Scene.markerOfGone)
      }
    }
  }

  static func details(
    _ judgement: AutomaticCleanup.Judgement, of rule: CleanupRule = .leftovers,
    journal: [CleanupRecord] = [], isPaused: Bool = false, hasLooked: Bool = true,
    now: Date = Scene.now
  ) -> CleanupRuleDetails {
    CleanupRuleDetails(
      of: rule, held: judgement.held, journal: journal, isPaused: isPaused, hasLooked: hasLooked,
      now: now, calendar: Moments.calendar(), locale: Moments.british)
  }

  @Test func `what a rule leaves is told by name, with its Project and the reason`() {
    var mac = WatchedMac.leftover
    mac.processes.append(Scene.browser)
    mac.connect(70, to: 200)

    let details = Self.details(mac.look())

    #expect(
      details.lines.map(\.text) == ["import.mjs in storefront: Example Browser is connected to it."]
    )
    #expect(details.moreText == nil)
    #expect(details.emptyText == nil)
  }

  @Test func `the other reasons of a line are in its help`() throws {
    var mac = WatchedMac.leftover
    mac.processes[0] = .make(
      200, path: WatchedMac.node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront,
      terminal: true, markers: Scene.markerOfGone)
    let judgement = mac.look()
    let obstacles = try #require(judgement.obstacles(to: 200))
    let line = try #require(Self.details(judgement).lines.first)

    #expect(obstacles.count > 1)
    #expect(line.text == "import.mjs in storefront: It runs in a terminal.")
    // The line may be cut short, so the help has all of it.
    #expect(line.help == ([line.text] + obstacles.dropFirst().map(\.text)).joined(separator: "\n"))
  }

  @Test func `the five largest are listed and the others are behind a count`() {
    var mac = Self.mac([
      ("one", 10), ("two", 90), ("three", 50), ("four", 50), ("five", 80), ("six", 70),
      ("seven", 20), ("eight", 60), ("nine", 5),
    ])

    let details = Self.details(mac.look())
    func names(_ lines: [CleanupRuleDetails.Line]) -> [String] {
      lines.map { String($0.text.prefix { $0 != " " }) }
    }

    #expect(names(details.lines) == ["two", "five", "six", "eight", "four"])
    #expect(details.moreText == "and 4 more")
    #expect(names(details.more) == ["three", "seven", "one", "nine"])
    #expect(Set((details.lines + details.more).map(\.id)).count == 9)
  }

  @Test func `one more than fits is one more`() {
    var mac = Self.mac((1...6).map { ("tool\($0)", 10) })

    #expect(Self.details(mac.look()).moreText == "and 1 more")
  }

  @Test func `each rule tells only of its own`() {
    var mac = WatchedMac(WatchedMac.script, WatchedMac.server)
    let judgement = mac.look()

    #expect(judgement.held.count == 2)
    #expect(
      Self.details(judgement).lines.map(\.text)
        == ["import.mjs in storefront: Quiet for 0 min of 30."])
    #expect(
      Self.details(judgement, of: .idleDevServers).lines.map(\.text)
        == ["dev.mjs in storefront: Quiet for 0m of 8h."])
  }

  // MARK: Nothing to clean up

  @Test func `a rule without anything to clean up says when it last had something`() throws {
    let now = try Moments.moment(28, 12, 13)
    func record(
      _ cause: CleanupRecord.Cause, day: Int, hour: Int, things: Int
    ) throws -> CleanupRecord {
      CleanupJournalTests.record(
        cause, at: try Moments.moment(day, 12, hour, 12), things: things)
    }
    let journal = [
      try record(.person, day: 28, hour: 10, things: 5),
      try record(.rule(.leftovers), day: 28, hour: 8, things: 3),
      try record(.rule(.leftovers), day: 27, hour: 8, things: 1),
      try record(.rule(.idleDevServers), day: 21, hour: 9, things: 1),
    ]
    func text(_ rule: CleanupRule, _ journal: [CleanupRecord]) -> String? {
      Self.details(.init(), of: rule, journal: journal, now: now).emptyText
    }

    #expect(
      text(.leftovers, journal) == "Nothing to clean up. Last time: today 8:12, 3 leftovers.")
    #expect(
      text(.idleDevServers, journal)
        == "Nothing to clean up. Last time: 21 Dec 9:12, 1 dev server.")
    #expect(text(.leftovers, []) == "Nothing to clean up.")
  }

  /// What it would take now is not among what it leaves, so nobody may say that there is nothing.
  @Test func `a rule that is paused does not say that there is nothing to clean up`() {
    #expect(Self.details(.init(), isPaused: true).emptyText == nil)

    var mac = WatchedMac.leftover
    let judgement = mac.look()
    #expect(!judgement.held.isEmpty)
    #expect(Self.details(judgement, isPaused: true).lines == Self.details(judgement).lines)
  }

  @Test func `a rule that was only just switched on says that the app is looking`() {
    #expect(Self.details(.init(), hasLooked: false).emptyText == "Looking…")
    // What stands in the way is said below its switch, and nothing else comes of the next look.
    #expect(Self.details(.init(), isPaused: true, hasLooked: false).emptyText == nil)
  }
}
