import AAMCore
import Foundation
import Testing

/// A Project is quiet when none of its Sessions has worked for two hours, whether they still run or
/// have ended. Then nobody uses its simulators and dev servers any more.
struct QuietProjectTests {
  let now = epoch.addingTimeInterval(500 * 3600)
  let alpha = Project(root: "/work/alpha")
  let beta = Project(root: "/work/beta")
  let root = ProcessRecord.make(100, path: "/opt/bin/claude", terminal: true)

  func ago(hours: Double) -> Date {
    now.addingTimeInterval(-hours * 3600)
  }

  func simulator(
    _ pid: Int32, parent: Int32 = 1, in project: Project, markers: [String: String] = [:]
  ) -> ProcessRecord {
    .make(
      pid, parent: parent,
      path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd",
      cwd: project.root, markers: markers)
  }

  func devServer(
    _ pid: Int32, in project: Project, markers: [String: String] = [:]
  ) -> ProcessRecord {
    .make(
      pid, path: "/opt/bin/node", arguments: ["node", "scripts/dev.mjs"], cwd: project.root,
      markers: markers)
  }

  /// A Session in Project alpha that rests since it was active so many hours ago.
  func resting(active hours: Double) -> Session {
    .make("s1", root: root, project: alpha.root, lastActivity: ago(hours: hours))
  }

  /// Memory of Sessions that ended so many hours ago, each in one of these Projects.
  func memory(ended: [(project: Project, hours: Double)]) -> Memory {
    var memory = Memory.empty
    for (number, session) in ended.enumerated() {
      let end = ago(hours: session.hours)
      memory.sessions[SessionID(harness: .claudeCode, value: "gone-\(number)")] =
        Memory.PastSession(
          project: session.project, title: nil, markers: ["ID": ["gone-\(number)"]],
          lastSeenAt: end, endedAt: end)
    }
    return memory
  }

  func findings(
    _ processes: [ProcessRecord], sessions: [Session] = [], memory: Memory
  ) -> [StaleFinding] {
    StalenessRules(ownUser: 501).findings(
      in: .of(processes, at: now, sessions: sessions, memory: memory), memory: memory,
      launch: LaunchState(readAt: now), now: now)
  }

  @Test func `each Project is quiet since the last of its own Sessions ended`() {
    // Many, because the order in which they are remembered is up to chance.
    let ended = (3...30).map { (alpha, Double($0)) } + (4...30).map { (beta, Double($0)) }
    let memory = memory(ended: ended + [(Project(root: "/work/gamma"), 1)])

    let result = findings([simulator(700, in: alpha), simulator(701, in: beta)], memory: memory)

    #expect(
      result.sorted { ($0.project?.root ?? "") < ($1.project?.root ?? "") }.map(\.reason)
        == [.projectQuiet(since: ago(hours: 3)), .projectQuiet(since: ago(hours: 4))])
  }

  /// How many hours ago the running Session was active and the other one ended, and for how long
  /// their Project has been quiet.
  static let rests: [(active: Double, ended: Double, quiet: Double?)] = [
    (5, 3, 3), (3, 5, 3), (5, 1, nil), (1, 5, nil),
  ]

  @Test(arguments: rests)
  func `a Project is quiet when its running Sessions rest and the others ended long enough ago`(
    active: Double, ended: Double, quiet: Double?
  ) {
    let result = findings(
      [root, simulator(700, in: alpha)], sessions: [resting(active: active)],
      memory: memory(ended: [(alpha, ended)]))

    let expected = quiet.map { StaleFinding.Reason.projectQuiet(since: ago(hours: $0)) }
    #expect(result.map(\.reason) == [expected].compactMap { $0 })
  }

  @Test(arguments: [(SessionState.unknown, Optional(5.0)), (.idle, nil), (.working, 5)])
  func `a Project is not quiet when its Session works or nobody can tell`(
    state: SessionState, active: Double?
  ) {
    let session = Session.make(
      "s1", root: root, project: alpha.root, state: state, lastActivity: active.map(ago))

    let result = findings(
      [root, simulator(700, in: alpha)], sessions: [session], memory: memory(ended: [(alpha, 5)]))

    #expect(result.isEmpty)
  }

  @Test func `a simulator is forgotten with what it started, and one left behind is found once`() {
    let result = findings(
      [
        simulator(700, in: alpha), simulator(701, parent: 700, in: alpha),
        simulator(702, in: alpha, markers: ["ID": "gone-0"]),
      ],
      memory: memory(ended: [(alpha, 5)]))

    #expect(result.map(\.kind) == [.forgottenInducedLoad, .ownerlessLeftover])
    #expect(result.map { $0.processes.map(\.pid) } == [[700, 701], [702]])
  }

  @Test func `a dev server that no Session started is in use until its Project is quiet`() {
    let server = devServer(800, in: alpha)
    func found(active: Double?, ended: Double) -> [StaleFinding.Kind] {
      var memory = memory(ended: [(alpha, ended)])
      memory.activity[server.key] = Memory.Activity(lastBusyAt: ago(hours: 9), isExact: true)
      return findings(
        [root, server], sessions: active.map { [resting(active: $0)] } ?? [], memory: memory
      ).map(\.kind)
    }

    #expect(found(active: 3, ended: 3) == [.idleDevServer])
    #expect(found(active: 1, ended: 3) == [])
    #expect(found(active: 3, ended: 1) == [])
    // Without a running Session there is nobody who could use it.
    #expect(found(active: nil, ended: 1) == [.idleDevServer])
  }

  @Test func `a dev server is not in use by a Session that came after the one that started it`() {
    let server = devServer(800, in: alpha, markers: ["ID": "gone-0"])
    var memory = memory(ended: [(alpha, 5)])
    memory.activity[server.key] = Memory.Activity(lastBusyAt: ago(hours: 4), isExact: true)

    let result = findings([root, server], sessions: [resting(active: 0)], memory: memory)

    #expect(result.map(\.kind) == [.idleDevServer])
  }

  @Test func `a Project is not quiet while somebody may work there whom nobody can place`() {
    let server = devServer(800, in: alpha)
    let stranger = ProcessRecord.make(
      810, path: "/opt/bin/node", cwd: alpha.root, markers: ["ID": "a"])
    var memory = memory(ended: [(alpha, 48)])
    memory.activity[server.key] = Memory.Activity(lastBusyAt: ago(hours: 9), isExact: true)
    func found(unknown: Set<String>) -> [StaleFinding.Kind] {
      StalenessRules(ownUser: 501).findings(
        in: .of(
          [simulator(700, in: alpha), server, stranger], at: now, memory: memory,
          unknownMarkers: ["ID": unknown]),
        memory: memory, launch: LaunchState(readAt: now), now: now
      ).map(\.kind)
    }

    #expect(Set(found(unknown: [])) == [.forgottenInducedLoad, .idleDevServer, .ownerlessLeftover])
    // It may be of a Session that lives, and that one may use the simulator and the server.
    #expect(found(unknown: ["a"]) == [])
  }

  @Test func `the past is gone through only when a Project has to be judged by it`() {
    let memory = memory(ended: (0..<12_000).map { (Project(root: "/work/project-\($0)"), 5) })
    let former = Project(root: "/work/project-0")
    let other = ProcessRecord.make(200, path: "/opt/bin/claude", terminal: true)
    let processes = [
      root, simulator(700, in: alpha), devServer(800, in: alpha),
      other, simulator(701, in: beta), devServer(801, in: beta),
      devServer(802, in: former), devServer(803, in: former, markers: ["ID": "gone-0"]),
      .make(900, path: "/opt/bin/watcher", cwd: former.root),
    ]
    /// Beta has a Session that works, and the third Project has none. So only alpha can ask for
    /// the past, and only when its Session has rested for long.
    func look(active: Double) -> Reading {
      let working = Session.make("s2", root: other, project: beta.root, state: .working)
      return .of(
        processes, at: now, sessions: [resting(active: active), working], memory: memory)
    }
    let (inUse, atRest) = (look(active: 1), look(active: 3))

    let launch = LaunchState(readAt: now)
    var (without, with): ([UInt64], [UInt64]) = ([], [])
    for _ in 0..<15 {
      without.append(
        cpuTime {
          _ = StalenessRules(ownUser: 501).findings(
            in: inUse, memory: memory, launch: launch, now: now)
        })
      with.append(
        cpuTime {
          _ = StalenessRules(ownUser: 501).findings(
            in: atRest, memory: memory, launch: launch, now: now)
        })
    }

    // Going through the past makes it two to six times as long, less so on a busy Mac. Were it
    // always gone through, the two would take the same.
    #expect(ratio(of: with, to: without) > 1.5)
  }
}
