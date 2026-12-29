import AAMCore
import Foundation
import Testing

/// What a person is told when a Cleanup is over, and what goes into the journal.
struct CleanupReportTests {
  typealias Scene = VerdictScene

  static let megabyte: UInt64 = 1 << 20

  static func tool(
    _ pid: Int32, parent: Int32 = 1, _ name: String, _ megabytes: UInt64
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/\(name)", cwd: Scene.storefront,
      footprint: megabytes * megabyte)
  }

  /// A server with two processes below it, and something else that has started nothing. Together
  /// they hold 412 MB.
  static let two = Scene.leftBehind(
    tool(200, "server", 300), tool(201, parent: 200, "esbuild", 40),
    tool(202, parent: 201, "worker", 5), tool(300, "importer", 67))

  /// What has started since the dialog was made. Its parent is gone by the time it is over.
  static func new(_ pid: Int32, _ name: String, group: Int32 = 200) -> ProcessRecord {
    AftermathTests.new(pid, parent: 1, group: group, name)
  }

  /// A Cleanup that went the way a test says. Whatever that says nothing about has exited.
  ///
  /// - Parameters:
  ///   - pids: What a person has chosen, each with what it has started.
  ///   - staying: What did not exit.
  ///   - meanwhile: What has started since the dialog was made.
  static func report(
    ending pids: [Int32] = [200, 300], in scene: Scene = two, staying: [Int32] = [],
    byForce: [Int32] = [], refused: [Int32: CleanupPlan.Reason] = [:],
    meanwhile: [ProcessRecord] = [], usedBefore: UInt64? = 48 << 30
  ) throws -> CleanupReport {
    let keys = scene.processes.filter { pids.contains($0.pid) }.map(\.key)
    let shown = try #require(scene.proposal(for: .processes(keys)))
    let ending = shown.ending.map(\.id)
    let running = staying + refused.filter { ![.gone, .zombie].contains($0.value) }.keys
    return CleanupReport(
      of: shown, shown: shown, confirming: scene.reading, facts: scene.facts,
      ended: ending.filter {
        !(staying + byForce).contains($0.pid) && refused[$0.pid] == nil
      },
      endedByForce: ending.filter { byForce.contains($0.pid) },
      refused: ending.compactMap { key in
        refused[key.pid].map { CleanupPlan.Refusal(process: key, reason: $0) }
      },
      after: Snapshot(
        takenAt: Scene.now + 5,
        processes: scene.processes.filter { running.contains($0.pid) } + meanwhile),
      usedBefore: usedBefore)
  }

  // MARK: What is gone

  @Test func `what is gone is counted the way a person would, with the memory it held`() throws {
    let report = try Self.report()

    #expect(report.things == 2)
    #expect(report.outcome == .init(ended: 4, endedByForce: 0, survived: 0, refused: 0))
    #expect(report.heldBytes == 412 * Self.megabyte)
    #expect(report.text == "2 things are gone: 4 processes exited. They held 412 MB.")
  }

  @Test func `one thing and one process are not called several`() throws {
    #expect(
      try Self.report(ending: [200]).text
        == "1 thing is gone: 3 processes exited. It held 345 MB.")
    #expect(
      try Self.report(ending: [300]).text == "1 thing is gone: 1 process exited. It held 67 MB.")
  }

  @Test(arguments: [
    ([201], "2 processes exited, 1 was ended by force"),
    ([200, 202], "1 process exited, 2 were ended by force"),
    ([200, 201, 202], "3 processes were ended by force"),
  ])
  func `what was ended by force is told`(byForce: [Int32], text: String) throws {
    #expect(
      try Self.report(ending: [200], byForce: byForce).text
        == "1 thing is gone: \(text). It held 345 MB.")
  }

  @Test func `one process that was ended by force is not called several`() throws {
    #expect(
      try Self.report(ending: [300], byForce: [300]).text
        == "1 thing is gone: 1 process was ended by force. It held 67 MB.")
  }

  // MARK: What is not

  /// The processes that exited held that much, and not the one thing that is gone.
  @Test func `one of which something still runs is not gone`() throws {
    let report = try Self.report(staying: [201])

    #expect(report.things == 1)
    #expect(report.outcome == .init(ended: 3, endedByForce: 0, survived: 1, refused: 0))
    #expect(report.heldBytes == 372 * Self.megabyte)
    #expect(
      report.text
        == "1 thing is gone: 3 processes exited. They held 372 MB. 1 process is still running.")
  }

  @Test func `nor is one of which something was left alone`() throws {
    let report = try Self.report(refused: [201: .protected, 202: .notAllowedHere])

    #expect(report.things == 1)
    #expect(report.outcome == .init(ended: 2, endedByForce: 0, survived: 0, refused: 2))
    #expect(
      report.text
        == "1 thing is gone: 2 processes exited. They held 367 MB. 2 processes were left alone.")
  }

  @Test func `when nothing is gone as a whole, the numbers say what happened`() throws {
    #expect(
      try Self.report(ending: [200], staying: [200]).text
        == "2 processes exited. They held 45 MB. 1 process is still running.")
    #expect(
      try Self.report(ending: [200], staying: [200], byForce: [201]).text
        == "1 process exited, 1 was ended by force. They held 45 MB. 1 process is still running.")
    #expect(
      try Self.report(ending: [200], staying: [200, 202], byForce: [201]).text
        == "1 process was ended by force. It held 40 MB. 2 processes are still running.")
    #expect(
      try Self.report(ending: [200], refused: [200: .protected, 201: .protected, 202: .protected])
        .text == "3 left alone.")
  }

  /// Between the look and the end. Nobody has left it alone, and nobody has ended it.
  @Test func `what has ended by itself is not counted at all`() throws {
    let report = try Self.report(refused: [202: .gone, 300: .zombie])

    #expect(report.things == 1)
    #expect(report.outcome == .init(ended: 2, endedByForce: 0, survived: 0, refused: 0))
    #expect(report.text == "1 thing is gone: 2 processes exited. It held 340 MB.")
  }

  @Test func `when all of it has ended by itself nobody has done anything`() throws {
    #expect(try Self.report(ending: [300], refused: [300: .gone]).didNothing)

    #expect(try !Self.report(ending: [300]).didNothing)
    #expect(try !Self.report(ending: [300], byForce: [300]).didNothing)
    #expect(try !Self.report(ending: [300], staying: [300]).didNothing)
    #expect(try !Self.report(ending: [300], refused: [300: .protected]).didNothing)
  }

  // MARK: Sessions

  /// What a Cleanup of the shell alone comes to when a Session runs in there.
  static func reportAroundSession(after: [ProcessRecord]) throws -> CleanupReport {
    let scene = ProposalAroundSessionsTests.scene(below: ProposalAroundSessionsTests.starters[0])
    let shown = try #require(scene.proposal(ending: 60, alone: true))
    #expect(shown.resume.map(\.command) == ["claude --resume a"])
    return CleanupReport(
      of: shown, shown: shown, confirming: scene.reading, facts: scene.facts,
      ended: shown.ending.map(\.id), endedByForce: [], refused: [],
      after: Snapshot(takenAt: Scene.now + 5, processes: after), usedBefore: nil)
  }

  /// A person was told that it may end too.
  @Test func `a Session that goes on is not offered to be reopened, until it closes`() throws {
    let window = ProposalAroundSessionsTests.window(below: 1)
    var report = try Self.reportAroundSession(after: [Scene.terminal, window])
    #expect(report.resume.isEmpty)

    report.follow(Snapshot(takenAt: Scene.now + 8, processes: [Scene.terminal]))

    #expect(report.resume.map(\.command) == ["claude --resume a"])
  }

  @Test func `a Session that has closed is offered to be reopened`() throws {
    #expect(try Self.reportAroundSession(after: [Scene.terminal]).resume.count == 1)
    // When macOS cannot say what runs, a command too many does no harm.
    #expect(try Self.reportAroundSession(after: []).resume.count == 1)
  }

  /// The terminals are in a server from before. iTerm2 has quit, and what becomes of them is up to
  /// what a person has chosen there.
  @Test func `a Session iTerm2 has taken along is offered to be reopened`() throws {
    let scene = ProposalAroundSessionsTests.Rules.inITerm()
    let shown = try #require(scene.proposal(ending: 80))
    let left = scene.processes.dropFirst()
    var report = CleanupReport(
      of: shown, shown: shown, confirming: scene.reading, facts: scene.facts,
      ended: shown.ending.map(\.id), endedByForce: [], refused: [],
      after: Snapshot(takenAt: Scene.now + 5, processes: Array(left)), usedBefore: nil)
    #expect(report.applications.map(\.hasQuit) == [true])
    #expect(report.resume.isEmpty)

    report.follow(Snapshot(takenAt: Scene.now + 8, processes: [Scene.browser]))

    #expect(report.resume.map(\.command) == ["claude --resume a"])
    #expect(report.outcome == .init(ended: 1, endedByForce: 0, survived: 0, refused: 0))
  }

  // MARK: Memory of the Mac

  @Test func `the memory in use is told once both figures are there`() throws {
    var report = try Self.report()
    #expect(report.usedBefore == 48 << 30)
    #expect(report.memoryText == nil)

    report.usedAfter = 44 << 30
    #expect(report.memoryText == "Memory in use on this Mac: 48 GB before, 44 GB now")

    var without = try Self.report(usedBefore: nil)
    without.usedAfter = 44 << 30
    #expect(without.memoryText == nil)
  }

  // MARK: What they have started meanwhile

  @Test func `what the ended ones have started meanwhile is named, each name once`() throws {
    let report = try Self.report(meanwhile: [
      Self.new(210, "esbuild"), Self.new(211, "node"), Self.new(212, "esbuild"),
    ])

    #expect(report.startedMeanwhile.map(\.id.pid) == [210, 211, 212])
    #expect(
      report.startedText
        == "3 processes they started meanwhile are still running: esbuild, node.")
    // They were on no list, so they change nothing about what is gone.
    #expect(report.things == 2)
  }

  @Test func `one of them is told as one`() throws {
    #expect(
      try Self.report(ending: [200], meanwhile: [Self.new(210, "node")]).startedText
        == "1 process it started meanwhile is still running: node.")
    #expect(try Self.report().startedText == nil)
  }

  @Test func `no more than five of them are named`() throws {
    let names = ["a1", "b2", "c3", "d4", "e5", "f6", "g7"]
    let many = names.enumerated().map { Self.new(210 + Int32($0), $1) }

    #expect(
      try Self.report(meanwhile: many).startedText
        == "7 processes they started meanwhile are still running: a1, b2, c3, d4, e5 and 2 more.")
  }

  @Test func `whoever ends before a person has decided is not offered to them any more`() throws {
    let (first, second) = (Self.new(210, "node"), Self.new(211, "esbuild"))
    var report = try Self.report(meanwhile: [first, second])

    // Something new has turned up. That is for the next dialog.
    report.follow(Snapshot(takenAt: Scene.now + 8, processes: [second, Self.new(212, "sh")]))

    #expect(report.startedMeanwhile.map(\.id.pid) == [211])
  }
}
