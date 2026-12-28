import AAMCore
import Foundation
import Testing

/// A marker nobody can place says that a process belongs to some Session, and perhaps to one that
/// lives. Such a process must never look like something a Session left behind.
struct UnknownMarkersTests {
  /// The moment somebody looks, long after everything here started.
  let now = epoch.addingTimeInterval(500 * 3600)
  let alpha = Project(root: "/work/alpha")
  let gone = SessionID(harness: .openCode, value: "gone")

  /// Memory of a Session in Project alpha that ended two days ago, and of who belonged to it.
  func memory(of processes: ProcessRecord...) -> Memory {
    var memory = Memory.empty
    let end = now.addingTimeInterval(-48 * 3600)
    memory.sessions[gone] = Memory.PastSession(
      project: alpha, title: nil, markers: ["ID": ["gone", "agent"]], lastSeenAt: end, endedAt: end)
    for process in processes {
      memory.lineage[process.key] = Memory.Lineage(session: gone, project: alpha)
    }
    return memory
  }

  func inventory(
    _ processes: [ProcessRecord], sessions: [Session] = [], memory: Memory = .empty,
    unknown: Set<String>
  ) -> Inventory {
    Attributor().inventory(
      of: Snapshot(takenAt: now, processes: processes), sessions: sessions, memory: memory,
      unknownMarkers: ["ID": unknown])
  }

  // MARK: Attribution

  @Test func `a process with such a marker is an ordinary process of the Project it runs in`()
    throws
  {
    let stranger = ProcessRecord.make(300, cwd: "/work/beta", markers: ["ID": "a"])

    let project = try #require(inventory([stranger], unknown: ["a"]).projects.first)

    #expect(project.project == Project(root: "/work/beta"))
    let found = try #require(project.loose.first)
    #expect(found.isOwnerUnknown)
    #expect(!found.isOrphan)
    #expect(found.formerSession == nil)
    #expect(found.evidence == .inferred)
  }

  @Test func `a Session that ended with such a marker has not left the process behind`() throws {
    let marked = ProcessRecord.make(300, cwd: "/work/alpha/web", markers: ["ID": "agent"])
    // The system hides the environment of its own programs, so only the past tells whose it is.
    let remembered = ProcessRecord.make(301, path: "/bin/zsh", cwd: "/work/alpha")
    let memory = memory(of: remembered)
    #expect(
      inventory([marked, remembered], memory: memory, unknown: []).projects.first?.loose
        .map(\.formerSession) == [gone, gone])

    let project = try #require(
      inventory([marked, remembered], memory: memory, unknown: ["agent"]).projects.first)

    #expect(project.project == alpha)
    #expect(project.loose.map(\.isOwnerUnknown) == [true, true])
    #expect(project.loose.map(\.isOrphan) == [false, false])
  }

  @Test func `a remembered process whose directory is hidden stays in its Session's Project`()
    throws
  {
    let hidden = ProcessRecord.make(301, path: "/bin/zsh", cwd: nil)

    let project = try #require(
      inventory([hidden], memory: memory(of: hidden), unknown: ["gone"]).projects.first)

    #expect(project.project == alpha)
    #expect(project.loose.map(\.isOwnerUnknown) == [true])
  }

  let root = ProcessRecord.make(100, path: "/opt/bin/opencode", terminal: true)

  @Test func `a marker a live Session claims is that Session's, whoever else cannot place it`()
    throws
  {
    let live = Session.make("s1", root: root, harness: .openCode, markers: ["ID": ["gone"]])
    let marked = ProcessRecord.make(300, markers: ["ID": "gone"])
    let remembered = ProcessRecord.make(301, path: "/bin/zsh")

    let result = inventory(
      [root, marked, remembered], sessions: [live], memory: memory(of: remembered),
      unknown: ["agent", "gone"])

    // The live one goes by the identifier of the one that ended, so it carries on for it.
    let group = try #require(result.projects.first?.sessions.first)
    #expect(group.processes.map(\.process.pid) == [100, 300, 301])
    #expect(group.processes.map(\.evidence) == [.tree, .tagged, .remembered])
    #expect(result.projects.flatMap(\.loose).isEmpty)
  }

  @Test func `a Session that shared a marker with one that lives may not have left the process`()
    throws
  {
    let live = Session.make("s1", root: root, harness: .openCode, markers: ["ID": ["agent"]])
    let remembered = ProcessRecord.make(301, path: "/bin/zsh", cwd: "/work/alpha")

    let result = inventory(
      [root, remembered], sessions: [live], memory: memory(of: remembered), unknown: [])

    let found = try #require(result.projects.first?.loose.first)
    #expect(found.process.pid == 301)
    #expect(found.isOwnerUnknown)
    #expect(!found.isOrphan)
  }

  @Test func `what such a process started is not left behind either`() throws {
    let parent = ProcessRecord.make(300, cwd: "/work/alpha", markers: ["ID": "a"])
    let child = ProcessRecord.make(301, parent: 300, path: "/bin/zsh", cwd: "/work/alpha")

    let loose = try #require(inventory([parent, child], unknown: ["a"]).projects.first?.loose)

    #expect(loose.map(\.process.pid) == [300, 301])
    #expect(loose.allSatisfy { $0.isOwnerUnknown && !$0.isOrphan })
  }

  @Test func `a process of a Session forgotten long ago is told by its identifier alone`() throws {
    let hidden = ProcessRecord.make(301, path: "/bin/zsh", cwd: "/work/alpha")
    var memory = memory(of: hidden)
    memory.sessions[gone] = nil

    let found = try #require(
      inventory([hidden], memory: memory, unknown: ["gone"]).projects.first?.loose.first)

    #expect(found.isOwnerUnknown)
    #expect(!found.isOrphan)
  }

  // MARK: Stale rules

  /// What the Session that ended has left running, and what each is found as.
  static let left: [(process: ProcessRecord, kind: StaleFinding.Kind)] = [
    (
      .make(300, path: "/opt/bin/tool", cwd: "/work/alpha", markers: ["ID": "gone"]),
      .ownerlessLeftover
    ),
    (
      .make(
        300, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"], cwd: "/work/alpha",
        markers: ["ID": "gone"]),
      .idleDevServer
    ),
    (
      .make(
        300, path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd",
        cwd: "/work/alpha", markers: ["ID": "gone"]),
      .ownerlessLeftover
    ),
  ]

  @Test(arguments: left)
  func `nothing whose marker cannot be placed is Stale`(
    process: ProcessRecord, kind: StaleFinding.Kind
  ) {
    var memory = memory()
    memory.activity[process.key] = Memory.Activity(
      lastBusyAt: now.addingTimeInterval(-24 * 3600), isExact: true)
    func found(unknown: Set<String>) -> [StaleFinding.Kind] {
      StalenessRules(ownUser: 501).findings(
        in: .of([process], at: now, memory: memory, unknownMarkers: ["ID": unknown]),
        memory: memory, launch: LaunchState(readAt: now), now: now
      ).map(\.kind)
    }

    #expect(found(unknown: ["other"]) == [kind])
    #expect(found(unknown: ["gone"]) == [])
  }

  @Test func `ending what was left behind leaves out what may belong to somebody`() {
    let left = ProcessRecord.make(
      300, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"], cwd: "/work/alpha",
      markers: ["ID": "gone"])
    let below = ProcessRecord.make(301, parent: 300, cwd: "/work/alpha", markers: ["ID": "a"])
    var memory = memory()
    for process in [left, below] {
      memory.activity[process.key] = Memory.Activity(
        lastBusyAt: now.addingTimeInterval(-24 * 3600), isExact: true)
    }

    let findings = StalenessRules(ownUser: 501).findings(
      in: .of([left, below], at: now, memory: memory, unknownMarkers: ["ID": ["a"]]),
      memory: memory, launch: LaunchState(readAt: now), now: now)

    #expect(findings.map { $0.processes.map(\.pid) } == [[300]])
  }
}
