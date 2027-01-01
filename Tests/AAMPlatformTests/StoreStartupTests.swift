import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct StoreStartupTests {
  let fixture: StoreLoadTests
  var store: Store { fixture.store }

  init() throws { fixture = try StoreLoadTests() }

  func timeline(_ boot: Double?, _ login: Double?) -> StartupTimeline {
    StartupTimeline(
      boot: boot.map(fixture.at), consoleLogin: login.map(fixture.at), userID: 501, processes: [])
  }

  @Test func `starting partway through a bucket prevents a full comparison after reopen`() throws {
    let early = timeline(-10, 0)
    let late = timeline(10, 20)
    try store.recordStartup(early, at: epoch)
    try store.recordStartup(late, at: fixture.at(20.8))
    let rows = [0, 20].flatMap { start in
      (0..<5).map { fixture.minute(Double(start + $0), ["Editor": 12]) }
    }
    try store.record([], load: rows)
    let reopened = try Store(url: fixture.url)
    let report = try #require(try reopened.startupReport(for: late, at: fixture.at(26)))
    #expect(report.current.summary?.cpuPercent == 12)
    #expect(report.current.monitorStartedAt == fixture.at(20.8))
    #expect(report.comparison == .incompleteOrDifferentCoverage)
  }

  @Test func `reopening a prior login cannot include a later login on that boot`() throws {
    let first = timeline(-10, 0)
    try store.recordStartup(first)
    try store.recordStartup(timeline(-10, 1.5))
    try store.record([], load: [fixture.minute(0, ["First": 5]), fixture.minute(2, ["Later": 8])])
    let report = try #require(try store.startupReport(for: first, at: fixture.at(8)))
    #expect(report.current.programs.map(\.program) == ["First"])
  }

  @Test func `a second login does not compare as another startup even with matching minutes`()
    throws
  {
    let later = timeline(10, 30)
    for event in [timeline(-10, 0), timeline(10, 11), later] { try store.recordStartup(event) }
    let load = [0, 30].flatMap { start in
      (0..<5).map { fixture.minute(Double(start + $0), ["Editor": 12]) }
    }
    try store.record([], load: load)
    let report = try #require(try store.startupReport(for: later, at: fixture.at(36)))
    #expect(report.previous?.login == epoch)
    #expect(report.comparison != .matchingMinutes)
  }

  @Test func `recording before any history survives reopening and keeps the first login per boot`()
    throws
  {
    let first = timeline(-20, 0)
    try store.recordStartup(first)
    let empty = try #require(try store.startupReport(for: first, at: epoch))
    #expect(empty.comparison == .firstRecordedBoot)
    #expect(empty.current.summary == nil)
    try store.record(
      [],
      load: [
        fixture.minute(0, ["First": 4]), fixture.minute(2, ["Later": 12]),
        fixture.minute(10, ["Now": 8], startedAt: fixture.at(9)),
      ])
    let later = timeline(-19.96, 1.5)
    try store.recordStartup(later)
    try store.recordStartup(later)
    let second = try #require(try store.startupReport(for: later, at: fixture.at(8)))
    #expect(second.previous == nil)
    #expect(second.current.programs.first?.program == "Later")
    let reopened = try Store(url: fixture.url)
    let current = timeline(9, 10)
    try reopened.recordStartup(current)
    let report = try #require(try reopened.startupReport(for: current, at: fixture.at(16)))
    #expect(report.previous?.login == epoch)
    #expect(report.previous?.programs.map(\.program) == ["First"])
    #expect(report.current.summary?.cpuPercent == 8)
    #expect(report.comparison == .incompleteOrDifferentCoverage)
    try reopened.prune(before: fixture.at(1))
    #expect(try reopened.startupReport(for: current, at: fixture.at(16))?.previous == nil)
  }

  @Test func `hourly rows never leak into a login and missing boot allows a standalone report`()
    throws
  {
    let current = timeline(nil, 0.5)
    try store.recordStartup(current)
    try store.record(
      [],
      load: [
        fixture.minute(0, ["Early": 60]), fixture.minute(1, ["Inside": 10]),
        fixture.minute(5, ["Late": 80]),
      ])
    let report = try #require(try store.startupReport(for: current, at: fixture.at(6)))
    #expect(report.current.programs.map(\.program) == ["Inside"])
    #expect(report.comparison == .unknownBoot)
    try store.joinMinutes(before: fixture.at(120))
    let older = try #require(try store.startupReport(for: current, at: fixture.at(121)))
    #expect(older.current.programs.isEmpty)
    #expect(older.current.summary?.cpuPercent == 10)
    #expect(try store.startupReport(for: timeline(0, nil), at: epoch) == nil)
  }

  @Test func `a new boot ends the previous window and only the nearest prior boot is used`() throws
  {
    for boot in [-20.0, -10, 2] { try store.recordStartup(timeline(boot, boot + 1)) }
    let first = timeline(20, 21)
    try store.recordStartup(first)
    try store.record(
      [],
      load: (3...7).map { fixture.minute(Double($0), ["Old": 5], startedAt: fixture.at(2)) }
        + (21...25).map { fixture.minute(Double($0), ["New": 10], startedAt: fixture.at(20)) })
    let report = try #require(try store.startupReport(for: first, at: fixture.at(26)))
    #expect(report.comparison == .matchingMinutes)
    #expect(report.previous?.summary?.cpuPercent == 5)
    try store.recordStartup(timeline(22.5, 23))
    let last = try #require(try store.startupReport(for: timeline(22.5, 23), at: fixture.at(30)))
    #expect(last.previous?.minutes.map(\.start) == [fixture.at(21)])
    #expect(last.comparison == .incompleteOrDifferentCoverage)
  }
}
