import AAMCore
import Foundation
import Testing

/// What still runs after a Cleanup because something that has ended started it while a person was
/// reading the dialog, or while it was ending.
struct AftermathTests {
  typealias Scene = VerdictScene

  static let later = Scene.now.timeIntervalSince(epoch) + 5
  static let vite = ProposalOfProcessTests.vite
  static let esbuild = ProposalOfProcessTests.esbuild
  static let worker = ProposalOfProcessTests.worker
  static let tree = ProposalOfProcessTests.tree

  /// Something that has started since the dialog was made.
  static func new(
    _ pid: Int32, parent: Int32, group: Int32? = nil, _ name: String = "new", zombie: Bool = false
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, group: group, path: "/opt/bin/\(name)", startedAfter: later,
      zombie: zombie)
  }

  /// - Parameters:
  ///   - before: What ran when the dialog was made.
  ///   - meanwhile: What has started since, and runs when a person says yes.
  ///   - after: What runs when it is over.
  func startedMeanwhile(
    ending pid: Int32 = 200, alone: Bool = false, _ before: Scene = tree,
    meanwhile: [ProcessRecord] = [], after: [ProcessRecord]
  ) throws -> [Int32] {
    let shown = try #require(before.proposal(ending: pid, alone: alone))
    let confirming = before.with { $0.processes += meanwhile }.reading
    return Aftermath.startedMeanwhile(
      shown: shown, confirming: confirming, after: Snapshot(takenAt: Scene.now, processes: after)
    ).map(\.pid)
  }

  /// The same process after the one that started it has ended.
  static func orphaned(_ process: ProcessRecord) -> ProcessRecord {
    .make(
      process.pid, group: process.groupID, path: process.executablePath, startedAfter: later)
  }

  // MARK: What counts

  @Test func `what a shown process has started since the dialog was made counts`() throws {
    let direct = Self.new(210, parent: 200)
    let below = Self.new(211, parent: 210)
    let deep = Self.new(212, parent: 202)

    #expect(
      try startedMeanwhile(
        meanwhile: [direct, below, deep],
        after: [Self.orphaned(direct), Self.orphaned(below), Self.orphaned(deep)])
        == [210, 211, 212])
  }

  @Test func `what it has started while it was ending counts by its process group`() throws {
    // It hangs below nothing when somebody looks again, but it is still in the group.
    let left = Self.new(210, parent: 1, group: 200)
    let below = Self.new(211, parent: 210)

    #expect(try startedMeanwhile(after: [left, below]) == [210, 211])
  }

  @Test func `what hangs below one that has ended but was not collected counts`() throws {
    let zombie = ProcessRecord.make(200, path: "node", zombie: true)

    #expect(
      try startedMeanwhile(after: [zombie, Self.new(210, parent: 200)]) == [210])
  }

  @Test func `of what started it, one that ran for a moment is enough`() throws {
    // Both have started after the dialog, and the first one has ended with the rest.
    let gone = Self.new(210, parent: 200)
    let left = Self.new(211, parent: 210)

    #expect(try startedMeanwhile(meanwhile: [gone, left], after: [Self.orphaned(left)]) == [211])
  }

  @Test func `it counts although somebody else has the number of what started it by now`() throws {
    let left = Self.new(210, parent: 200)

    #expect(
      try startedMeanwhile(
        meanwhile: [left], after: [Self.new(200, parent: 1, "other"), Self.orphaned(left)])
        == [210])
  }

  // MARK: What does not

  @Test func `what ran before never counts, not even in the same process group`() throws {
    let sibling = ProcessRecord.make(290, group: 200, path: "/opt/bin/sibling")

    #expect(
      try startedMeanwhile(Self.tree.with { $0.processes.append(sibling) }, after: [sibling]) == [])
  }

  @Test func `what a person has spared does not count, nor does what that has started`() throws {
    let new = Self.new(210, parent: 201)
    let own = Self.new(211, parent: 200)

    #expect(
      try startedMeanwhile(
        alone: true, meanwhile: [new, own], after: [Self.esbuild, Self.worker, new, own]) == [211])
  }

  @Test func `what works on for one that did not end is not left over`() throws {
    let new = Self.new(210, parent: 200)

    #expect(try startedMeanwhile(meanwhile: [new], after: [Self.vite, new]) == [])
  }

  @Test func `something else that has started meanwhile does not count`() throws {
    let other = Self.new(210, parent: 1)
    let inOther = Self.new(211, parent: 70)
    let inGroupOfOther = Self.new(212, parent: 1, group: 70)

    #expect(
      try startedMeanwhile(
        meanwhile: [other, inOther],
        after: [other, inOther, inGroupOfOther, Scene.browser]) == [])
  }

  @Test func `what was shown does not count, nor what has ended itself`() throws {
    #expect(
      try startedMeanwhile(
        after: [Self.worker, Self.new(210, parent: 1, group: 200, zombie: true)]) == [])
  }

  @Test func `somebody else who has got the number of one that ended does not count`() throws {
    // It leads a group of its own, and the group of the other one is gone.
    #expect(try startedMeanwhile(after: [Self.new(202, parent: 1)]) == [])
  }

  /// Numbers are given out again while somebody looks, so two processes can seem to have started
  /// each other.
  @Test func `a circle does not count, and comes to an end`() throws {
    #expect(
      try startedMeanwhile(after: [Self.new(210, parent: 211), Self.new(211, parent: 210)]) == [])
  }

  // MARK: Engines

  /// A window that has started the shared service, with a tool in there for somebody else.
  static let engine = ProcessRecord.make(
    200, parent: 100, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--service"])
  static let window = ProposalOfSessionTests.connected().with {
    $0.processes.removeAll { $0.pid == 200 }
    $0.processes.append(engine)
  }

  @Test func `the service a window has started does not count, nor do its tools, old or new`()
    throws
  {
    let tool = Self.new(230, parent: 200)
    let ofShell = Self.new(231, parent: 220)

    #expect(
      try startedMeanwhile(
        ending: 100, Self.window, meanwhile: [tool, ofShell],
        after: Self.window.processes.filter { ![100, 101].contains($0.pid) } + [tool, ofShell])
        == [])
  }

  @Test func `a service that has started since does not count either`() throws {
    let service = ProcessRecord.make(
      240, parent: 100, group: 100, path: "/opt/bin/opencode",
      arguments: ["opencode", "serve", "--service"], startedAfter: Self.later)
    let tool = Self.new(241, parent: 240, group: 100)
    let before = Self.window
    let shown = try #require(before.proposal(ending: 100))
    let confirming = before.with {
      $0.processes += [service, tool]
      $0.engines.append(Engine(root: service.key, harness: .openCode, comesBack: true))
    }.reading

    let started = Aftermath.startedMeanwhile(
      shown: shown, confirming: confirming,
      after: Snapshot(
        takenAt: Scene.now,
        processes: [
          Self.orphaned(service), tool, Self.new(242, parent: 240, group: 100),
          // Nobody can tell whether the window or the service has started this one.
          Self.new(243, parent: 1, group: 100),
        ]))

    #expect(started.isEmpty)
  }

  @Test func `what the service itself has started counts when that has ended`() throws {
    let scene = ProposalOfEngineTests.service(.idle, more: ProposalOfEngineTests.tool)
    let new = Self.new(210, parent: 201)

    #expect(try startedMeanwhile(scene, meanwhile: [new], after: [Self.orphaned(new)]) == [210])
  }
}
