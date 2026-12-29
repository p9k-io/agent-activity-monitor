import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam` tells about memory. The processes are made up, because nobody can say beforehand
/// what a real one holds.
struct MemoryReportTests {
  static let megabyte: UInt64 = 1 << 20

  let root = ProcessRecord.make(
    100, path: "/opt/bin/claude", rss: 900 * megabyte, footprint: 400 * megabyte)
  let server = ProcessRecord.make(
    101, parent: 100, path: "/opt/bin/node", rss: 700 * megabyte, footprint: 250 * megabyte)
  /// Another user's process, of which only the resident memory is known.
  let helper = ProcessRecord.make(
    102, parent: 100, path: "/usr/bin/sudo", rss: 30 * megabyte, user: 0)

  // Held by the three together: 400 + 250 + 30 = 680 MB. Resident: 900 + 700 + 30 = 1630 MB.
  let held = JSONValue.integer(680 << 20)
  let resident = JSONValue.integer(1630 << 20)

  /// In no Session.
  let stranger = ProcessRecord.make(
    900, path: "/usr/libexec/other", cwd: "/", rss: 90 * megabyte, footprint: 20 * megabyte)

  /// In the Project of the Session, and stale with it.
  let machine = ProcessRecord.make(
    710, path: "/usr/libexec/com.apple.Virtualization.VirtualMachine", rss: 2000 * megabyte,
    footprint: 1500 * megabyte, terminal: false)

  /// One Session with the first three processes. Nobody has touched it for more than a day.
  var reading: Reading {
    let source = ScriptedSource([.of(root, server, helper, stranger, machine)])
    let adapter = ClaudeLike(lastActivityAt: epoch.addingTimeInterval(-25 * 3600))
    return Observer(source: source, adapters: [adapter]).observe()
  }

  /// A report the way a script or an agent reads it.
  func json(_ report: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(report))
  }

  @Test func `a Session tells what it holds beside its resident memory`() throws {
    let session = try #require(try json(SessionsReport(reading))["sessions"]?.array?.first)

    #expect(session["memoryBytes"] == held)
    #expect(session["residentBytes"] == resident)
  }

  @Test func `a process tells what it holds beside its resident memory`() throws {
    let report = try json(ProcessesReport(reading, includeUnattributed: true))

    let detail = try #require(report["projects"]?.array?.first?["sessions"]?.array?.first)
    let rows = try #require(detail["processes"]?.array)
    #expect(
      rows.map { $0["memoryBytes"] }
        == [.integer(400 << 20), .integer(250 << 20), .integer(30 << 20)])
    #expect(
      rows.map { $0["residentBytes"] }
        == [.integer(900 << 20), .integer(700 << 20), .integer(30 << 20)])
    let outside = try #require(report["unattributed"]?.array?.first)
    #expect(outside["memoryBytes"] == .integer(20 << 20))
    #expect(outside["residentBytes"] == .integer(90 << 20))

    // The Session a command runs in is told in the same rows.
    let group = try #require(reading.inventory.session(owning: 100))
    let mine = try json(MineReport(takenAt: epoch, group: group))
    #expect(mine["session"] == detail["session"])
    #expect(mine["processes"] == detail["processes"])
  }

  @Test func `a Culprit tells what it holds beside its resident memory`() throws {
    let usage = Usage([root.key: 60, stranger.key: 40])
    let culprits = CulpritRanker().culprits(in: reading.inventory, usage: usage)

    let report = try json(CulpritsReport(reading, intervalSeconds: 1, culprits: culprits))

    let rows = try #require(report["culprits"]?.array)
    #expect(rows.map { $0["memoryBytes"] } == [held, .integer(20 << 20)])
    #expect(rows.map { $0["residentBytes"] } == [resident, .integer(90 << 20)])
  }

  @Test func `a finding tells what it holds beside its resident memory`() throws {
    let findings = StalenessRules(ownUser: 501).findings(
      in: reading, memory: .empty, launch: LaunchState(readAt: epoch), now: epoch)

    let report = try json(StaleReport(reading, findings: findings, memory: .empty))

    let rows = try #require(report["findings"]?.array)
    #expect(rows.map { $0["kind"] } == [.string("forgottenInducedLoad"), .string("idleSession")])
    // What another user runs in the Session goes on, so nobody gets the memory of that back.
    #expect(rows.map { $0["memoryBytes"] } == [.integer(1500 << 20), .integer(650 << 20)])
    #expect(rows.map { $0["residentBytes"] } == [.integer(2000 << 20), .integer(1600 << 20)])
    // Both can be cleaned up.
    #expect(report["reclaimableBytes"] == .integer((1500 + 650) << 20))
  }

  @Test func `below what is Stale stands what all of it holds`() {
    let findings = StalenessRules(ownUser: 501).findings(
      in: reading, memory: .empty, launch: LaunchState(readAt: epoch), now: epoch)
    func text(of findings: [StaleFinding]) -> String {
      StaleReport(reading, findings: findings, memory: .empty).text(now: epoch)
    }

    let held = Format.memory((1500 + 650) << 20)
    #expect(text(of: findings).contains("\n\nAll of it together holds \(held).\n"))
    #expect(text(of: []).contains("\n\nNothing is Stale.\n"))
  }

  /// What `aam report` is made of: one Session that held 300 MB at most, with 800 MB resident.
  var usage: UsageRows { usage(held: 300 * Self.megabyte) }

  func usage(held: UInt64) -> UsageRows {
    let (alpha, session) = (Project(root: "/work/alpha"), SessionID(harness: .codex, value: "s"))
    return UsageRows(
      UsageReport(
        totals: [
          UsageTotal(project: alpha, session: session, kind: .testRunner, cpuSeconds: 90)
        ],
        peaks: [
          UsagePeak(
            project: alpha, session: session, residentBytes: 800 * Self.megabyte,
            memoryBytes: held)
        ], titles: [:]),
      days: 1, since: epoch)
  }

  @Test func `a report tells the most a Session held beside the most that was resident`() throws {
    let row = try #require(try json(usage)["sessions"]?.array?.first)

    #expect(row["peakMemoryBytes"] == .integer(300 << 20))
    #expect(row["peakResidentBytes"] == .integer(800 << 20))
  }

  /// An older version has not measured it, and nothing that runs holds nothing.
  @Test func `a report does not take what nobody has measured for none`() throws {
    let row = try #require(try json(usage(held: 0))["sessions"]?.array?.first)

    #expect(row["peakMemoryBytes"] == nil)
    #expect(row["peakResidentBytes"] == .integer(800 << 20))
    #expect(!usage(held: 0).text.contains("0 MB"))
  }

  @Test func `the tables show what is held and leave the resident memory out`() throws {
    let reading = reading
    let group = try #require(reading.inventory.session(owning: 100))
    let culprits = CulpritRanker().culprits(in: reading.inventory, usage: Usage([root.key: 60]))
    let findings = StalenessRules(ownUser: 501).findings(
      in: reading, memory: .empty, launch: LaunchState(readAt: epoch), now: epoch)

    check(SessionsReport(reading).table(now: epoch), shows: [680], not: [1630])
    check(
      ProcessesReport(reading, includeUnattributed: true).text, shows: [400, 250, 30, 20],
      not: [900, 700, 90])
    check(
      MineReport(takenAt: epoch, group: group).text(now: epoch), shows: [680, 400, 250, 30],
      not: [1630, 900, 700])
    check(
      CulpritsReport(reading, intervalSeconds: 1, culprits: culprits).table, shows: [680],
      not: [1630])
    check(
      StaleReport(reading, findings: findings, memory: .empty).text(now: epoch),
      shows: [650, 1500], not: [680, 1600, 1630, 2000])
    check(usage.text, shows: [300], not: [800])
  }

  /// Looks for amounts of memory, given in megabytes, among what a person reads.
  func check(
    _ text: String, shows shown: [UInt64], not hidden: [UInt64],
    at location: SourceLocation = #_sourceLocation
  ) {
    for megabytes in shown {
      #expect(text.contains(Format.memory(megabytes << 20)), sourceLocation: location)
    }
    for megabytes in hidden {
      #expect(!text.contains(Format.memory(megabytes << 20)), sourceLocation: location)
    }
  }
}
