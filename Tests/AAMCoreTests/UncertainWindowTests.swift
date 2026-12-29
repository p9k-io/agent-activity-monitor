import AAMCore
import Foundation
import Testing

/// A window that may show another conversation than the one it is known for. How long that one has
/// rested says little then, so what the window itself did counts as well, and what it has started.
struct UncertainWindowTests {
  let now = epoch.addingTimeInterval(500 * 3600)
  let window = ProcessRecord.make(100, path: "/opt/bin/opencode", terminal: true)
  /// The server it has for itself. That starts everything else.
  let server = ProcessRecord.make(
    101, parent: 100, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--stdio"])
  let script = ProcessRecord.make(
    104, parent: 101, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"])
  let simulator = ProcessRecord.make(
    700, path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd",
    cwd: "/work/alpha")

  func ago(hours: Double) -> Date {
    now.addingTimeInterval(-hours * 3600)
  }

  /// A Session whose conversation was last worked in so many hours ago.
  func session(active hours: Double, mayShowAnother: Bool = true) -> Session {
    .make(
      "ses_a", root: window, harness: .openCode, state: .idle, lastActivity: ago(hours: hours),
      markers: ["ID": ["ses_a"]],
      mayShow: mayShowAnother
        ? OtherConversation(id: SessionID(harness: .openCode, value: "ses_b"), title: nil) : nil)
  }

  /// Memory of when each of these last worked, in hours before now. Whoever is not among them is
  /// not watched.
  func memory(_ worked: [(ProcessRecord, Double)], isExact: Bool = true) -> Memory {
    var memory = Memory.empty
    memory.activityAsOf = now
    for (process, hours) in worked {
      memory.activity[process.key] = Memory.Activity(
        lastBusyAt: ago(hours: hours), isExact: isExact)
    }
    return memory
  }

  func findings(
    _ processes: [ProcessRecord], _ session: Session, _ memory: Memory
  ) -> [StaleFinding] {
    StalenessRules(ownUser: 501).findings(
      in: .of(processes, at: now, sessions: [session], memory: memory), memory: memory,
      launch: LaunchState(readAt: now), now: now)
  }

  /// For how many hours the conversation has rested, the window and a script it has started, and
  /// since when the Session counts as idle.
  static let rests: [(conversation: Double, window: Double, script: Double, idle: Double?)] = [
    (30, 26, 40, 26), (30, 40, 26, 26), (25, 40, 40, 25), (30, 3, 40, nil), (30, 40, 3, nil),
    (20, 40, 40, nil),
  ]

  @Test(arguments: rests)
  func `a Session is idle since the last of its conversation and its window`(
    conversation: Double, window rested: Double, script ran: Double, idle: Double?
  ) {
    let expected = idle.map { StaleFinding.Reason.sessionIdle(since: ago(hours: $0)) }

    // Whether somebody watched it stop or only saw it doing nothing since.
    for isExact in [true, false] {
      let memory = memory([(window, rested), (server, 40), (script, ran)], isExact: isExact)
      let found = findings([window, server, script], session(active: conversation), memory)
      #expect(found.map(\.reason) == [expected].compactMap(\.self))
    }
  }

  @Test func `a window that works, or that nobody watches, is not judged`() {
    for watched in [[], [(window, 0)], [(server, 40)]] as [[(ProcessRecord, Double)]] {
      #expect(findings([window, server], session(active: 30), memory(watched)).isEmpty)
    }
  }

  /// It keeps up with what the servers of all other windows write, so it works whenever somebody
  /// works in one of those.
  @Test(arguments: [0, 3, 26, nil])
  func `what its own server does says nothing about a window`(hours: Double?) {
    let served = hours.map { [(server, $0)] } ?? []

    let found = findings([window, server], session(active: 30), memory([(window, 40)] + served))

    #expect(found.map(\.reason) == [.sessionIdle(since: ago(hours: 30))])
  }

  /// A script, an MCP server, two other agents, and a server that anybody can come to.
  static let others: [ProcessRecord] = [
    ("/opt/bin/node", ["node", "jobs/import.mjs"]),
    ("/opt/bin/node", ["node", "/opt/lib/node_modules/@playwright/mcp/cli.js"]),
    ("/opt/bin/codex", ["codex", "exec"]), ("/opt/bin/opencode", ["opencode", "run"]),
    ("/opt/bin/opencode", ["opencode", "serve", "--port", "4096"]),
  ].map { .make(105, parent: 101, path: $0, arguments: $1) }

  @Test(arguments: others)
  func `whatever else it has started counts, also when nobody watches it`(process: ProcessRecord) {
    func found(_ worked: [(ProcessRecord, Double)]) -> [StaleFinding.Reason] {
      findings(
        [window, server, process], session(active: 30),
        memory([(window, 40), (server, 40)] + worked)
      ).map(\.reason)
    }

    #expect(found([(process, 0)]) == [])
    #expect(found([(process, 26)]) == [.sessionIdle(since: ago(hours: 26))])
    #expect(found([]) == [])
  }

  @Test func `neither what has ended nor what has come loose stands in for the window`() {
    let ended = ProcessRecord.make(102, parent: 100, path: "/opt/bin/node", zombie: true)
    let loose = ProcessRecord.make(103, path: "/opt/bin/node", markers: ["ID": "ses_a"])
    let memory = memory([(window, 40), (server, 40), (loose, 0)])

    let found = findings([window, server, ended, loose], session(active: 30), memory)

    #expect(found.map(\.reason) == [.sessionIdle(since: ago(hours: 30))])
  }

  @Test func `a window that shows what it is known for is judged at the first look`() {
    let found = findings([window, server], session(active: 30, mayShowAnother: false), .empty)

    #expect(found.map(\.reason) == [.sessionIdle(since: ago(hours: 30))])
  }

  @Test func `its Project is quiet no earlier than the window`() {
    func quiet(_ memory: Memory) -> [StaleFinding.Reason] {
      findings([window, server, simulator], session(active: 5), memory).map(\.reason)
    }

    #expect(quiet(memory([(window, 3), (server, 4)])) == [.projectQuiet(since: ago(hours: 3))])
    #expect(quiet(memory([(window, 3), (server, 0)])) == [.projectQuiet(since: ago(hours: 3))])
    #expect(quiet(memory([(window, 1), (server, 4)])) == [])
    #expect(quiet(.empty) == [])
  }
}
