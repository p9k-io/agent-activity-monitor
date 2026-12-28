import AAMCore
import Foundation
import Testing

/// What a person hears of a Cleanup the rules have decided, and what goes into the journal.
struct CleanupOrderReportTests {
  static let megabyte: UInt64 = 1 << 20

  static func process(
    _ pid: Int32, parent: Int32 = 1, _ name: String, _ megabytes: UInt64
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/\(name)", cwd: VerdictScene.storefront,
      footprint: megabytes * megabyte)
  }

  /// Three things a Session has left behind, seven processes that hold 412 MB.
  static let leftovers = [
    process(200, "importer", 300), process(201, parent: 200, "worker", 20),
    process(202, parent: 201, "worker", 10), process(210, "exporter", 50),
    process(211, parent: 210, "worker", 20), process(220, "viewer", 10),
    process(221, parent: 220, "worker", 2),
  ]
  /// A dev server with a helper. Together they hold 612 MB.
  static let server = [process(300, "server", 600), process(301, parent: 300, "worker", 12)]
  /// It has started nothing.
  static let alone = process(400, "linter", 2)

  /// Something the rules have found. What a process has started is found with it.
  static func finding(_ rule: CleanupRule, _ pids: Int32...) -> StaleFinding {
    let processes = (leftovers + server + [alone]).filter { pids.contains($0.pid) }
    return StaleFinding(
      kind: rule == .leftovers ? .ownerlessLeftover : .idleDevServer,
      reason: rule == .leftovers
        ? .orphan(formerSession: VerdictScene.gone, since: VerdictScene.ago(hours: 5))
        : .serverIdle(since: VerdictScene.ago(hours: 9)),
      title: processes[0].name, project: Project(root: VerdictScene.storefront), session: nil,
      processes: processes.map(\.key), memoryBytes: 0)
  }

  static let allLeftovers = [
    finding(.leftovers, 200), finding(.leftovers, 210), finding(.leftovers, 220),
  ]
  static let oneServer = finding(.idleDevServers, 300)

  /// What is told after everything the rules have found was asked to exit.
  ///
  /// - Parameters:
  ///   - staying: What did not exit.
  ///   - refused: What nobody touched after all.
  func report(
    _ findings: [StaleFinding], staying: [Int32] = [],
    refused: [Int32: CleanupPlan.Reason] = [:]
  ) throws -> CleanupOrderReport {
    var mac = WatchedMac().with {
      $0.processes = Self.leftovers + Self.server + [Self.alone]
      $0.given = findings
      $0.rules.leftoversAfter = .seconds(60)
      $0.rules.devServersAfter = .seconds(60)
    }
    // A rule waits for ten minutes after it was switched on.
    let order = try #require(mac.rest(minutes: 11).order)
    return CleanupOrderReport(
      of: order, in: Reading.of(mac.processes).tree,
      planner: CleanupPlanner(ownUser: 501, protected: []),
      ended: order.targets.map(\.key).filter {
        !staying.contains($0.pid) && refused[$0.pid] == nil
      },
      survived: order.targets.map(\.key).filter { staying.contains($0.pid) },
      refused: order.targets.compactMap { target in
        refused[target.pid].map { CleanupPlan.Refusal(process: target.key, reason: $0) }
      })
  }

  // MARK: How long it holds

  /// The Mac may have slept in between, or somebody has set the clock back.
  @Test func `an order holds for five seconds`() throws {
    var mac = WatchedMac.leftover
    let order = try #require(mac.rest(minutes: 60).order)

    #expect([0, 0.2, 5].allSatisfy { order.isFresh(at: order.takenAt + $0) })
    #expect([-0.5, 5.1, 6, 28_800].allSatisfy { !order.isFresh(at: order.takenAt + $0) })
  }

  // MARK: What is told

  @Test func `the message counts what a person would, with the memory it held`() throws {
    #expect(CleanupOrderReport.title == "Cleaned up")
    #expect(
      try report(Self.allLeftovers).text
        == "3 leftovers of ended Sessions are gone: 7 processes. They held 412 MB.")
    #expect(
      try report([Self.oneServer]).text == "1 dev server is gone: 2 processes. It held 612 MB.")
    #expect(
      try report(Self.allLeftovers + [Self.oneServer]).text
        == "3 leftovers of ended Sessions and 1 dev server are gone: 9 processes. "
        + "They held 1 GB.")
  }

  @Test func `one leftover is told as one`() throws {
    #expect(
      try report([Self.finding(.leftovers, 400)]).text
        == "1 leftover of an ended Session is gone: 1 process. It held 2 MB.")
  }

  @Test func `one of which something still runs is not gone, and the message says what is left`()
    throws
  {
    #expect(
      try report(Self.allLeftovers, staying: [202]).text
        == "2 leftovers of ended Sessions are gone: 6 processes. They held 402 MB. "
        + "1 process is still running.")
    #expect(
      try report(Self.allLeftovers, refused: [201: .notAllowedHere, 221: .notAllowedHere]).text
        == "1 leftover of an ended Session is gone: 5 processes. They held 390 MB. "
        + "2 processes were left alone.")
  }

  @Test func `when nothing is gone as a whole, the numbers say what happened`() throws {
    #expect(
      try report([Self.finding(.leftovers, 200)], staying: [202]).text
        == "2 exited, 1 still running.")
    #expect(
      try report(Self.allLeftovers, staying: [202, 221], refused: [210: .notAllowedHere]).text
        == "4 exited, 2 still running, 1 left alone.")
  }

  @Test func `when nothing has ended there is nothing to tell, and nothing to write down`() throws {
    let report = try report(
      [Self.finding(.leftovers, 210), Self.oneServer], staying: [210, 211],
      refused: [300: .notAllowedHere, 301: .gone])

    #expect(report.text == nil)
    #expect(report.records(at: epoch) { "c1" }.isEmpty)
  }

  // MARK: What goes into the journal

  @Test func `each rule has an entry of its own`() throws {
    var count = 0
    let entries = try report(Self.allLeftovers + [Self.oneServer], staying: [211])
      .records(at: epoch + 3) {
        count += 1
        return "c\(count)"
      }

    #expect(entries.map(\.id) == ["c1", "c2"])
    #expect(entries.map(\.cause) == [.rule(.leftovers), .rule(.idleDevServers)])
    #expect(entries.map(\.at) == [epoch + 3, epoch + 3])
    #expect(entries.map(\.things) == [2, 1])
    #expect(entries.map(\.heldBytes) == [392 * Self.megabyte, 612 * Self.megabyte])
    #expect(
      entries.map(\.programs)
        == [["importer", "exporter", "worker", "viewer"], ["server", "worker"]])
    #expect(
      entries.map(\.outcome) == [
        .init(ended: 6, endedByForce: 0, survived: 1, refused: 0),
        .init(ended: 2, endedByForce: 0, survived: 0, refused: 0),
      ])
    // Nobody has measured it for them.
    #expect(entries.allSatisfy { $0.usedBefore == nil && $0.usedAfter == nil })
  }

  /// The server was started by what a Session has left behind, so either rule would end it.
  @Test func `what both rules wanted counts once, for the one that has found it`() throws {
    let both = [Self.finding(.leftovers, 200), Self.finding(.idleDevServers, 201)]
    let report = try report(both)

    #expect(
      report.text
        == "1 leftover of an ended Session and 1 dev server are gone: 3 processes. "
        + "They held 330 MB.")
    let entries = report.records(at: epoch) { "c1" }
    #expect(entries.map(\.things) == [1, 1])
    #expect(entries.map(\.outcome.ended) == [1, 2])
    #expect(entries.map(\.heldBytes) == [300 * Self.megabyte, 30 * Self.megabyte])

    // What has started it is not gone for as long as it runs.
    let staying = try self.report(both, staying: [201])
    #expect(staying.text == "2 exited, 1 still running.")
    #expect(staying.records(at: epoch) { "c1" }.map(\.things) == [0, 0])
  }

  @Test func `one that both rules have found is one thing`() throws {
    let report = try report([
      Self.finding(.leftovers, 200), Self.finding(.idleDevServers, 200),
    ])

    #expect(
      report.text == "1 leftover of an ended Session is gone: 3 processes. It held 330 MB.")
    #expect(report.records(at: epoch) { "c1" }.map(\.cause) == [.rule(.leftovers)])
  }
}
