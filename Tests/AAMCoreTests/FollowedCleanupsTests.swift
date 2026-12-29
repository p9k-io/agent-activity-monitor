import AAMCore
import Foundation
import Testing

/// That what exits a little later still counts for the Cleanup that has asked it to.
struct FollowedCleanupsTests {
  typealias Orders = CleanupOrderReportTests
  typealias Others = CleanupReportOfOthersTests
  typealias Reports = CleanupReportTests
  typealias Scene = VerdictScene

  /// An application with a page. It was asked to quit and has a question first.
  static let quitting = [Others.browser, Others.page]

  static func confirmed(staying: [Int32] = [70, 71]) throws -> CleanupReport {
    try Reports.report(ending: [70], in: Others.withBrowser, staying: staying)
  }

  /// One leftover with a worker. It was asked by a rule and has something to finish.
  static func ordered(staying: [Int32] = [210, 211]) throws -> CleanupOrderReport {
    try Orders().report([Orders.finding(.leftovers, 210)], staying: staying)
  }

  /// What runs so many seconds after `date`, besides something that has nothing to do with it.
  static func look(
    _ seconds: TimeInterval, after date: Date, running: [ProcessRecord] = []
  ) -> Snapshot {
    Snapshot(
      takenAt: date + seconds, processes: [.make(900, path: "/opt/bin/other")] + running)
  }

  // MARK: How long

  @Test func `a Cleanup of a person is followed until all it has asked has ended`() throws {
    let report = try Self.confirmed()
    var followed = FollowedCleanups()
    followed.add(report, id: "c1")

    #expect(followed.follow(Self.look(5, after: report.endedAt, running: Self.quitting)) == .init())

    let first = followed.follow(Self.look(300, after: report.endedAt, running: [Others.page]))
    #expect(first.confirmed.map(\.key) == ["c1"])
    #expect(first.confirmed["c1"]?.applications.map(\.hasQuit) == [true])
    #expect(first.confirmed["c1"]?.record(id: "c1")?.outcome.survived == 1)

    let second = followed.follow(Self.look(310, after: report.endedAt))
    #expect(second.confirmed["c1"]?.record(id: "c1")?.outcome.ended == 2)
    #expect(followed.follow(Self.look(320, after: report.endedAt)) == .init())
  }

  @Test func `so is one of the rules`() throws {
    let report = try Self.ordered()
    var followed = FollowedCleanups()
    followed.add(report)

    #expect(
      followed.follow(Self.look(5, after: report.endedAt, running: Orders.leftovers)) == .init())

    let news = followed.follow(Self.look(300, after: report.endedAt))
    #expect(
      news.ordered.map(\.text) == [
        "1 leftover of an ended Session is gone: 2 processes. It held 70 MB."
      ])
    #expect(news.ordered.first?.records.map(\.id) == ["c1"])
    #expect(followed.follow(Self.look(310, after: report.endedAt)) == .init())
  }

  /// Later nobody can tell any more whether it was because of that.
  @Test func `what exits more than ten minutes later has nothing to do with it`() throws {
    let (confirmed, ordered) = (try Self.confirmed(), try Self.ordered())
    for (seconds, counts) in [(600.0, true), (601, false), (8 * 3600, false)] {
      var followed = FollowedCleanups()
      followed.add(confirmed, id: "c1")
      #expect(
        followed.follow(Self.look(seconds, after: confirmed.endedAt)).confirmed.isEmpty
          != counts)

      followed = FollowedCleanups()
      followed.add(ordered)
      #expect(
        followed.follow(Self.look(seconds, after: ordered.endedAt)).ordered.isEmpty != counts)
    }
  }

  @Test func `a look that lists nobody says nothing`() throws {
    let report = try Self.ordered()
    var followed = FollowedCleanups()
    followed.add(report)

    #expect(followed.follow(Snapshot(takenAt: report.endedAt + 5, processes: [])) == .init())
    #expect(followed.follow(Self.look(10, after: report.endedAt)).ordered.count == 1)
  }

  /// What was measured then is on show until there is something newer.
  @Test func `what was measured since is still known when more has ended`() throws {
    let report = try Self.confirmed()
    var followed = FollowedCleanups()
    followed.add(report, id: "c1")

    followed.remember(usedAfter: 47 << 30, of: "c1")

    let news = followed.follow(Self.look(60, after: report.endedAt))
    #expect(news.confirmed["c1"]?.usedAfter == 47 << 30)
  }

  // MARK: Whose it is

  /// A rule has asked it and it goes on, so the person ends it by hand.
  @Test func `what another Cleanup has asked since counts for that one alone`() throws {
    let ordered = try Self.ordered()
    let left = Scene.leftBehind(Orders.leftovers[3], Orders.leftovers[4])
    let byHand = try Reports.report(ending: [210], in: left, staying: [211])
    var followed = FollowedCleanups()
    followed.add(ordered)

    followed.add(byHand, id: "c2")

    let news = followed.follow(Self.look(60, after: byHand.endedAt))
    #expect(news.confirmed["c2"]?.outcome.ended == 2)
    #expect(news.ordered.isEmpty)
  }

  /// Nothing may have come of that one: something has changed, and the person has let it be.
  @Test func `what a person is ending right now waits until that is over`() throws {
    let ordered = try Self.ordered()
    var followed = FollowedCleanups()
    followed.add(ordered)
    let now = Set(Orders.leftovers.map(\.key))

    #expect(
      followed.follow(Self.look(60, after: ordered.endedAt), besides: now) == .init())

    #expect(followed.follow(Self.look(63, after: ordered.endedAt)).ordered.count == 1)
  }
}
