import AAMCore
import Foundation
import Testing

/// An engine works for many Sessions and belongs to none of them, whoever started it. What it
/// runs belongs to the Session it runs that for, as far as that is known.
struct AttributorEngineTests {
  let now = epoch.addingTimeInterval(500 * 3600)

  /// The first window that needed the engine started it, so the engine hangs below that window.
  let window = ProcessRecord.make(100, path: "/opt/bin/opencode", terminal: true)
  let ofWindow = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node")
  let service = ProcessRecord.make(200, parent: 100, path: "/opt/bin/opencode", cwd: "/work/alpha")
  /// Runs the shells of everybody.
  let terminals = ProcessRecord.make(201, parent: 200, path: "/opt/lib/opencode-pty")
  let shared = ProcessRecord.make(202, parent: 200, path: "/opt/bin/search-mcp")
  /// The system does not tell what its own programs have in their environment.
  let shellA = ProcessRecord.make(210, parent: 201, path: "/bin/zsh")
  let toolA = ProcessRecord.make(211, parent: 210, path: "/opt/bin/node", markers: ["ID": "ses_a"])
  let shellB = ProcessRecord.make(220, parent: 201, path: "/bin/zsh")
  let toolB = ProcessRecord.make(221, parent: 220, path: "/opt/bin/node", markers: ["ID": "ses_b"])

  var all: [ProcessRecord] {
    [window, ofWindow, service, terminals, shared, shellA, toolA, shellB, toolB]
  }
  var engine: Engine { Engine(root: service.key, harness: .openCode, comesBack: true) }

  /// The Session of the window, which has something running in the engine as well.
  func shown(state: SessionState = .idle, lastActivity: Date? = nil) -> Session {
    .make(
      "ses_a", root: window, harness: .openCode, state: state, lastActivity: lastActivity,
      markers: ["ID": ["ses_a"]], branches: [shellA], engines: [service])
  }

  /// A Session without a window, with these branches in the engine.
  func windowless(
    _ value: String, branches: [ProcessRecord], state: SessionState = .idle,
    lastActivity: Date? = nil
  ) -> Session {
    .make(
      value, root: service, harness: .openCode, project: "/work/beta", state: state,
      lastActivity: lastActivity, markers: ["ID": [value]], ownsRoot: false, branches: branches,
      engines: [service])
  }

  func look(
    _ processes: [ProcessRecord], _ sessions: [Session], remembering memory: inout Memory
  ) -> Reading {
    let snapshot = Snapshot(takenAt: now, processes: processes)
    let inventory = Attributor().inventory(
      of: snapshot, sessions: sessions, engines: [engine], memory: memory)
    let reading = Reading(snapshot: snapshot, sessions: sessions, inventory: inventory)
    memory.absorb(reading)
    return reading
  }

  func look(_ processes: [ProcessRecord], _ sessions: [Session]) -> Reading {
    var memory = Memory.empty
    return look(processes, sessions, remembering: &memory)
  }

  // MARK: Whose what is

  @Test func `an engine is nobody's, and what it runs for a Session is that Session's`() throws {
    let result = look(all, [shown(), windowless("ses_b", branches: [shellB])]).inventory

    let first = try #require(result.session(owning: 100))
    #expect(first.processes.map(\.process.pid) == [100, 101, 210, 211])
    #expect(first.processes.map(\.evidence) == [.tree, .tree, .tagged, .tagged])
    let second = try #require(result.session(owning: 221))
    #expect(second.id.value == "ses_b")
    #expect(second.processes.map(\.process.pid) == [220, 221])
    #expect(second.processes.map(\.evidence) == [.tagged, .tagged])

    #expect(result.engines.map(\.engine) == [engine])
    #expect(result.engines.first?.processes.map(\.process.pid) == [200, 201, 202])
    #expect(result.engines.first?.processes.map(\.evidence) == [.tree, .tree, .tree])
    #expect(result.engines.first?.processes.first?.kind == .harness)
    #expect(result.unattributed.isEmpty)
    #expect(result.projects.flatMap(\.loose).isEmpty)
  }

  @Test func `a Session whose window started the engine does not hold it`() throws {
    let alone = Session.make("ses_a", root: window, harness: .openCode)

    let result = look(all, [alone]).inventory

    #expect(result.session(owning: 100)?.processes.map(\.process.pid) == [100, 101])
    #expect(
      result.engines.first?.processes.map(\.process.pid) == [200, 201, 202, 210, 211, 220, 221])
  }

  @Test func `an engine that nobody's window started is listed as well`() {
    let service = ProcessRecord.make(200, path: "/opt/bin/opencode", cwd: "/work/alpha")

    let result = look([service, shared], []).inventory

    // It has a working directory in a Project and no terminal, and is no daemon of that Project.
    #expect(result.engines.first?.processes.map(\.process.pid) == [200, 202])
    #expect(result.projects.isEmpty)
    #expect(result.unattributed.isEmpty)
  }

  @Test func `a marker says nothing about what an engine runs`() {
    // Whoever started the engine left that in its environment, and everything below has it too.
    let inherited = ["ID": "ses_a"]
    let service = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/opencode", markers: inherited)
    let shared = ProcessRecord.make(
      202, parent: 200, path: "/opt/bin/search-mcp", markers: inherited)
    var memory = Memory.empty
    for process in [service, shared] {
      memory.lineage[process.key] = Memory.Lineage(
        session: shown().id, project: Project(root: "/work/alpha"))
    }

    let result = look([window, service, shared], [shown()], remembering: &memory).inventory

    #expect(result.session(owning: 100)?.processes.map(\.process.pid) == [100])
    #expect(result.engines.first?.processes.map(\.process.pid) == [200, 202])
  }

  @Test func `a Session started in a branch owns what it started itself`() throws {
    let inner = ProcessRecord.make(212, parent: 210, path: "/opt/bin/claude", terminal: true)
    let ofInner = ProcessRecord.make(213, parent: 212, path: "/opt/bin/node")
    let nested = Session.make("s1", root: inner)

    let result = look(all + [inner, ofInner], [shown(), nested]).inventory

    #expect(result.session(owning: 213)?.id == nested.id)
    #expect(result.session(owning: 213)?.processes.map(\.process.pid) == [212, 213])
    #expect(result.session(owning: 100)?.processes.map(\.process.pid) == [100, 101, 210, 211])
  }

  // MARK: Several looks

  @Test func `Sessions without a window leave each other's processes alone`() {
    // They have one and the same root, and that is no sign that they are one Session.
    let sessions = [
      windowless("ses_b", branches: [shellB]), windowless("ses_a", branches: [shellA]),
    ]
    let detached = ProcessRecord.make(300, path: "/opt/bin/node", markers: ["ID": "ses_b"])
    var memory = Memory.empty

    for _ in 1...3 {
      let result = look(
        [service, terminals, shellA, toolA, shellB, toolB, detached], sessions,
        remembering: &memory
      ).inventory
      #expect(result.session(owning: 211)?.processes.map(\.process.pid) == [210, 211])
      #expect(result.session(owning: 221)?.processes.map(\.process.pid) == [220, 221, 300])
      #expect(result.engines.first?.processes.map(\.process.pid) == [200, 201])
      #expect(memory.sessions.keys.map(\.value).sorted() == ["ses_a", "ses_b"])
      #expect(memory.lineage[toolA.key]?.session.value == "ses_a")
      #expect(memory.lineage[toolB.key]?.session.value == "ses_b")
      #expect(memory.lineage[service.key] == nil)
    }
  }

  @Test func `a Session goes on when its window is closed, with everything it had`() {
    let detached = ProcessRecord.make(300, path: "/bin/zsh")
    var memory = Memory.empty
    _ = look(
      all + [ProcessRecord.make(300, parent: 101, path: "/bin/zsh")], [shown()],
      remembering: &memory)
    #expect(memory.lineage[detached.key]?.session.value == "ses_a")

    let result = look(
      [service, terminals, shellA, toolA, detached], [windowless("ses_a", branches: [shellA])],
      remembering: &memory
    ).inventory

    #expect(result.session(owning: 211)?.processes.map(\.process.pid) == [210, 211, 300])
    #expect(result.session(owning: 211)?.processes.last?.evidence == .remembered)
    #expect(memory.sessions[shown().id]?.endedAt == nil)
  }

  // MARK: What it was started with

  /// Claude Code started the engine, in a shell of `ses_a`. So everything the engine runs has the
  /// markers of both as well.
  let claude = ProcessRecord.make(400, path: "/opt/bin/claude", terminal: true)
  let started = ProcessRecord.make(
    200, path: "/opt/bin/opencode", markers: ["BY": "s1", "ID": "ses_a"])
  var starter: Session { .make("s1", root: claude, markers: ["BY": ["s1"]]) }

  /// Something that left the engine and runs on its own.
  func detached(_ pid: Int32, markers: [String: String]) -> ProcessRecord {
    .make(pid, path: "/opt/bin/node", cwd: "/work/beta", markers: markers)
  }

  @Test func `what an engine was started with counts only where there is nothing else`() {
    let processes = [
      claude, started, detached(300, markers: ["BY": "s1", "ID": "ses_b"]),
      detached(301, markers: ["BY": "s1"]), detached(302, markers: started.markers),
    ]

    let result = look(processes, [starter, windowless("ses_b", branches: [])]).inventory

    #expect(result.session(owning: 300)?.id.value == "ses_b")
    #expect(result.session(owning: 400)?.processes.map(\.process.pid) == [400, 301, 302])
  }

  @Test func `whoever started the engine is asked last about what was left behind`() {
    var memory = Memory.empty
    _ = look(
      [claude, started], [starter, windowless("ses_b", branches: [])], remembering: &memory)
    let left = detached(300, markers: ["BY": "s1", "ID": "ses_b"])
    let other = detached(301, markers: ["BY": "s1"])
    /// Whose each of the two was, by identifier. Nil where nobody can tell.
    func former(_ sessions: [Session], unknown: [String: Set<String>] = [:]) -> [Int32: String?] {
      let running = [started, left, other] + (sessions.isEmpty ? [] : [claude])
      let loose = Attributor().inventory(
        of: Snapshot(takenAt: now, processes: running),
        sessions: sessions, engines: [engine], memory: memory, unknownMarkers: unknown
      ).projects.flatMap(\.loose)
      return Dictionary(
        uniqueKeysWithValues: loose.map {
          ($0.process.pid, $0.isOwnerUnknown ? nil : $0.formerSession?.value)
        })
    }

    #expect(former([]) == [300: "ses_b", 301: "s1"])
    // It may have started more than the engine. As long as it lives, or nobody can tell, it may
    // need both.
    #expect(former([starter]) == [:])
    #expect(former([], unknown: ["BY": ["s1"]]) == [300: nil, 301: nil])
  }

  // MARK: The tree of a look

  @Test func `whoever has a Reading has the tree with the engine cut off`() {
    let reading = look(all, [shown()])

    #expect(reading.engines == reading.inventory.engines)
    #expect(reading.tree.descendants(of: 100).map(\.pid) == [101])
    #expect(reading.tree.descendants(of: 200).count == 6)
  }

  // MARK: Ending things

  /// What is proposed for a subject by a look that found this.
  func propose(
    _ subject: CleanupSubject, in reading: Reading, findings: [StaleFinding] = []
  ) -> CleanupProposal? {
    CleanupProposer(
      reading: reading, planner: CleanupPlanner(ownUser: 501, protected: []), memory: .empty,
      findings: findings, groups: [], requests: [], facts: MachineFacts()
    ).proposal(for: subject)
  }

  @Test func `ending the Session whose window started the engine leaves the engine alone`() throws {
    let reading = look(all, [shown(), windowless("ses_b", branches: [shellB])])

    let proposal = try #require(propose(.session(shown().id), in: reading))

    #expect(Set(proposal.targets.map(\.process.pid)).isDisjoint(with: [200, 201, 202, 220, 221]))
    #expect(proposal.targets.map(\.process.pid).contains(100))
  }

  @Test func `an Idle session whose window started the engine is found without it`() throws {
    let idle = shown(lastActivity: now.addingTimeInterval(-30 * 3600))
    let others = windowless("ses_b", branches: [shellB], state: .working)
    let reading = look(all, [idle, others])

    let findings = StalenessRules(ownUser: 501).findings(
      in: reading, memory: .empty, launch: LaunchState(readAt: now), now: now)

    let found = try #require(findings.first)
    #expect(findings.count == 1)
    #expect(found.session == idle.id)
    #expect(Set(found.processes.map(\.pid)).isDisjoint(with: [200, 201, 202, 220, 221]))
    let proposal = try #require(
      propose(.findings(findings.map(FindingReference.init)), in: reading, findings: findings))
    #expect(
      Set(proposal.targets.map(\.process.pid)).isDisjoint(with: [200, 201, 202, 220, 221]))
  }

  @Test func `a Session without a window has nothing to end as a whole`() {
    let session = windowless("ses_b", branches: [shellB])

    let reading = look(all, [session])

    #expect(propose(.session(session.id), in: reading) == nil)
  }

  @Test func `a Session without a window is no Idle session, and its tools are judged alone`()
    throws
  {
    let server = ProcessRecord.make(
      222, parent: 220, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"],
      markers: ["ID": "ses_b"])
    let old = now.addingTimeInterval(-30 * 3600)
    var memory = Memory.empty
    memory.activity[server.key] = Memory.Activity(lastBusyAt: old, isExact: true)
    func findings(_ state: SessionState) -> [StaleFinding] {
      let session = windowless(
        "ses_b", branches: [shellB], state: state, lastActivity: old)
      return StalenessRules(ownUser: 501).findings(
        in: look(all + [server], [session]), memory: memory,
        launch: LaunchState(readAt: now), now: now)
    }

    #expect(findings(.idle).map(\.kind) == [.idleDevServer])
    #expect(findings(.idle).first?.processes.map(\.pid) == [222])
    #expect(findings(.working).isEmpty)
  }
}
