import AAMCore
import Foundation
import Testing

/// A window of OpenCode can have a server of its own.
///
/// That keeps up with what the servers of all other windows write, so it does something whenever
/// somebody works in one of those, even days after a person has touched its own window. Whether it
/// works for its own Session, the state of the Session tells.
struct OwnServerTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let window = ProcessRecord.make(
    100, parent: 90, path: "/opt/bin/opencode", cwd: Scene.storefront, terminal: true)
  static let server = ProcessRecord.make(
    101, parent: 100, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--stdio"])
  /// Whatever the Session starts hangs below its server.
  static let script = ProcessRecord.make(
    102, parent: 101, path: Rules.node, arguments: ["node", "jobs/import.mjs"])

  /// Such a window with a script, last active so many hours ago.
  static func scene(
    _ state: SessionState = .idle, active hours: Double = 30, _ more: ProcessRecord...
  ) -> Scene {
    Scene(
      processes: [Scene.terminal, Scene.shell, window, server, script] + more,
      sessions: [
        .make(
          "a", root: window, harness: .openCode, project: Scene.storefront,
          title: "Checkout redesign", state: state, lastActivity: Scene.ago(hours: hours),
          resume: "opencode --session a")
      ])
  }

  /// What is asked when the Session ends, and when it is cleaned up as something Stale.
  func dialogs(_ scene: Scene) throws -> [CleanupProposal] {
    let stale = scene.findings.map(FindingReference.init)
    return try [.session(scene.id("a")), .findings(stale)].map {
      try #require(scene.proposal(for: $0))
    }
  }

  static let doings: [IdleTime] = [
    .busy(since: nil), .busy(since: Scene.ago(hours: 3)), Rules.seen(minutes: 1),
    Rules.seen(minutes: 5), .idle(since: Scene.ago(minutes: 3), exactly: false), .notWatched,
  ]

  @Test(arguments: doings)
  func `whatever its server does, a window nobody touched can go`(doing: IdleTime) throws {
    let scene = Self.scene().with { $0.idle[101] = doing }

    #expect([100, 101, 102].map { scene.verdict(of: $0)?.kind } == [.canGo, .canGo, .canGo])
    #expect(scene.verdict(of: 101)?.reason == "No activity for 1d 6h.")
    for dialog in try dialogs(scene) {
      #expect(dialog.signalled == [100, 101, 102])
      #expect(dialog.cautions.isEmpty)
    }
  }

  /// Somebody types in the window, a script goes on, or the Session has started another agent.
  static let workers: [(pid: Int32, more: [ProcessRecord])] = [
    (100, []), (102, []),
    (103, [.make(103, parent: 102, path: "/opt/bin/codex", arguments: ["codex", "exec"])]),
    (103, [.make(103, parent: 102, path: "/opt/bin/opencode", arguments: ["opencode", "run"])]),
  ]

  @Test(arguments: workers)
  func `whatever else works in it speaks against that`(
    pid: Int32, more: [ProcessRecord]
  ) throws {
    let scene = Self.scene().with {
      $0.processes += more
      $0.idle[pid] = .busy(since: nil)
    }

    #expect(scene.verdict(of: 100)?.kind == .yourCall)
    #expect(
      scene.verdict(of: 100)?.reason == "No activity for 1d 6h, but it is still working.")
    #expect(try dialogs(scene).allSatisfy { $0.keys.contains { $0.hasPrefix("busy:") } })
  }

  @Test(arguments: [
    (SessionState.waiting, "It has been waiting for your answer for 1d 6h."),
    (
      .background,
      "No activity for 1d 6h, but work it started is still running in the background."
    ),
  ])
  func `what a person has to know is told instead of what its server does`(
    state: SessionState, reason: String
  ) {
    let scene = Self.scene(state).with { $0.idle[101] = .busy(since: nil) }

    #expect(scene.verdict(of: 100)?.kind == .yourCall)
    #expect(scene.verdict(of: 100)?.reason == reason)
  }

  /// The one that several windows share is called the same and is a Harness as well.
  @Test func `it is a part of the Harness like its window`() throws {
    let scene = Self.scene()

    #expect(scene.profile(of: 100)?.kind == .harness)
    #expect(scene.profile(of: 101)?.kind == .harness)
    #expect(scene.profile(of: 102)?.kind == .other)
    #expect(try #require(scene.proposal(ending: 101)).ending.first?.kind == .harness)
  }

  @Test func `one that others can come to and one below another Harness are not`() {
    let arguments = ["opencode", "serve"]
    let forOthers = Self.scene(
      .idle, active: 30,
      .make(110, parent: 100, path: "/opt/bin/opencode", arguments: arguments + ["--port", "4096"]))
    let elsewhere = Scene.session(
      .idle, active: 30,
      .make(200, parent: 100, path: "/opt/bin/opencode", arguments: arguments + ["--stdio"]))

    #expect(forOthers.profile(of: 110)?.kind == .other)
    #expect(elsewhere.profile(of: 200)?.kind == .other)
  }

  /// It has started that one itself, and somebody may use it.
  @Test func `a server of OpenCode that another Harness has started counts`() {
    let server = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/opencode", arguments: ["opencode", "serve"])
    let scene = Scene.session(.idle, active: 30, server).with { $0.idle[200] = .busy(since: nil) }

    #expect(
      scene.verdict(of: 100)?.reason == "No activity for 1d 6h, but it is still working.")
  }

  /// Its agent has started that one, and it answers whoever comes to its port.
  @Test func `a server for others counts below a window of OpenCode as well`() {
    for parent: Int32 in [100, 102] {
      let scene = Self.scene(
        .idle, active: 30,
        .make(
          110, parent: parent, path: "/opt/bin/opencode",
          arguments: ["opencode", "serve", "--port", "4096"])
      ).with { $0.idle[110] = .busy(since: nil) }

      #expect(
        scene.verdict(of: 100)?.reason == "No activity for 1d 6h, but it is still working.")
    }
  }

  @Test func `a window that rests is not in use because of its server`() {
    let scene = Self.scene(active: 5).with { $0.idle[101] = .busy(since: nil) }

    #expect(scene.verdict(of: 100)?.kind == .yourCall)
    #expect(
      scene.verdict(of: 100)?.reason == "Its Session \"Checkout redesign\" has been idle for 5h 0m."
    )
    // Of the server itself it is true.
    #expect(scene.verdict(of: 101)?.reason == "It is working right now.")
    let typing = scene.with { $0.idle[100] = .busy(since: nil) }
    #expect(typing.verdict(of: 100)?.reason == "It is working right now.")
  }

  @Test func `a server run from the OpenCode sources belongs to its window`() {
    let server = ProcessRecord.make(
      101, parent: 100, path: "/opt/bin/bun",
      arguments: ["bun", "/work/opencode/packages/cli/src/index.ts", "serve", "--stdio"])
    #expect(server.isOpenCode)
    #expect(ProgramCatalog.standard.program(of: server).label == "OpenCode · server")
  }

  @Test func `whoever ends the server and not the window is told that it works`() throws {
    let scene = Self.scene().with { $0.idle[101] = .busy(since: nil) }

    let dialog = try #require(scene.proposal(ending: 101))

    #expect(dialog.keys.contains("busy:OpenCode"))
  }

  @Test func `the same is true when the window cannot be ended and what it hangs below can`() throws
  {
    let scene = Self.scene().with {
      $0.processes[2] = .make(
        100, parent: 90, path: "/opt/bin/opencode", cwd: Scene.storefront, user: 0)
      $0.idle[101] = .busy(since: nil)
    }

    let dialog = try #require(
      scene.proposal(for: .processes([Scene.shell.key, Self.server.key])))

    #expect(dialog.signalled == [90, 101, 102])
    #expect(dialog.keys.contains { $0.hasPrefix("busy:OpenCode") })
  }

  @Test func `when nobody can tell what the Session does, the work of its server counts`() throws {
    let scene = Self.scene(.unknown).with { $0.idle[101] = .busy(since: nil) }

    let dialog = try #require(scene.proposal(for: .session(scene.id("a"))))

    #expect(dialog.keys == ["unknown:opencode:a", "busy:opencode:a"])
  }

  @Test func `one of two windows ends with its server, whatever that does`() throws {
    let second = ProcessRecord.make(
      300, parent: 90, path: "/opt/bin/opencode", cwd: Scene.storefront, terminal: true)
    let scene = Self.scene().with {
      $0.processes.append(second)
      $0.idle[101] = .busy(since: nil)
      $0.sessions = [
        .make(
          "a", root: second, harness: .openCode, project: Scene.storefront,
          title: "Checkout redesign", lastActivity: Scene.ago(hours: 5),
          otherWindows: [Self.window])
      ]
    }

    #expect(try #require(scene.proposal(ending: 100)).keys == ["inside:opencode:a"])
  }
}
