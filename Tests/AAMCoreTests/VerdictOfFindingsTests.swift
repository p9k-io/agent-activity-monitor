import AAMCore
import Foundation
import Testing

/// A finding is one thing: it goes as a whole or not at all, and things that only use each other
/// go together.
struct VerdictOfFindingsTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests
  typealias Case = VerdictRulesTests.Case

  /// Something the Session that has ended left behind.
  static func left(
    _ pid: Int32, parent: Int32 = 1, _ path: String, _ arguments: [String] = []
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: path, arguments: arguments, cwd: Scene.storefront,
      markers: Scene.markerOfGone)
  }

  /// Every process that can go.
  func canGo(_ scene: Scene) -> Set<Int32> {
    Set(scene.profiler.profiles().filter { $0.verdict.kind == .canGo }.map(\.process.pid))
  }

  // MARK: As a whole

  static let family = Scene.leftBehind(
    left(200, "/opt/bin/node", ["node", "jobs/import.mjs"]),
    left(201, parent: 200, "/opt/bin/worker"), left(202, parent: 201, "/opt/bin/worker"),
    left(210, "/opt/bin/node", ["node", "jobs/import.mjs"]))

  static let whole: [Case] = [
    Case("leftovers", .canGo, "Its Session ended 5h 2m ago.", in: family),
    Case(
      "leftovers of which one still works", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: family.with { $0.idle[202] = .busy(since: nil) }),
    Case(
      "leftovers of which nobody has watched one", .yourCall,
      "Its Session ended 5h 2m ago, but nobody has watched whether it still works.",
      in: family.with { $0.idle[210] = .notWatched }),
    Case(
      "leftovers when nobody asked who is connected", .yourCall,
      "Its Session ended 5h 2m ago, but macOS does not say who is connected to it.",
      in: family.with { $0.sockets = nil }),
    Case(
      "leftovers of which one keeps the Mac awake", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps this Mac awake.",
      in: family.with { $0.keepAwake = [201] }),
    Case(
      "leftovers of which a person keeps one", .yourCall, "You chose to keep it.",
      in: family.with { $0.kept = Rules.keeping(left(201, parent: 200, "/opt/bin/worker")) }),
    Case(
      "a Session nobody touched for a day", .canGo, "No activity for 1d 6h.",
      in: .session(.idle, active: 30, Rules.importJob, .make(201, parent: 200))),
    Case(
      "a Session that waits for an answer", .yourCall,
      "It has been waiting for your answer for 1d 6h.",
      in: .session(.waiting, active: 30, Rules.importJob, .make(201, parent: 200))),
  ]

  @Test(arguments: whole)
  func `all processes of a finding have the same Verdict`(row: Case) throws {
    let finding = try #require(row.scene.findings.first)
    let verdicts = try finding.processes.map { try #require(row.scene.verdict(of: $0.pid)) }

    #expect(row.scene.findings.count == 1)
    #expect(verdicts.count > 2)
    #expect(verdicts.allSatisfy { $0 == verdicts[0] })
    #expect(verdicts[0].kind == row.kind)
    #expect(verdicts[0].reason == row.reason)
  }

  @Test func `a process can go exactly when nothing speaks against the finding it is in`() {
    let scene = Scene.session(
      .working, Rules.importJob, Rules.mcpServer(110, after: 100),
      Rules.mcpServer(120, after: 9000),
      Scene.browser, .make(60, path: "/usr/libexec/exampled"), .make(61, path: "/opt/bin/example"),
      Self.left(300, "/opt/bin/one"), Self.left(301, parent: 300, "/opt/bin/worker"),
      Self.left(310, "/opt/bin/two"), Self.left(320, "/opt/bin/three"),
      .make(330, path: Rules.gradle.executablePath, arguments: Rules.gradle.arguments)
    ).with {
      $0.memory = Scene.leftBehind().memory
      $0.idle[310] = .busy(since: nil)
      $0.sockets = .connecting([(70, 320)])
    }

    // The older copy of the server is a finding as well, and so are the two others that were left.
    #expect(
      Set(scene.findings.flatMap(\.processes).map(\.pid)) == [110, 300, 301, 310, 320, 330])
    #expect(canGo(scene) == [300, 301, 330])
  }

  @Test func `a leftover that works does not hold those of other programs`() {
    let scene = Scene.leftBehind(
      Self.left(200, "/opt/bin/python3", ["python3", "jobs/train.py"]),
      Self.left(210, "/opt/bin/files-mcp"), Self.left(220, "/opt/bin/files-mcp")
    ).with { $0.idle[200] = .busy(since: nil) }

    #expect(canGo(scene) == [210, 220])
  }

  @Test func `whatever would end with something has to be able to go as well`() {
    // Below the server that was left behind runs an application, which is no finding.
    let server = Self.left(200, "/opt/bin/node", Rules.dev)
    let scene = Scene.leftBehind(
      server, .make(201, parent: 200, path: "/Applications/Example.app/Contents/MacOS/Example"))

    #expect(canGo(scene) == [])
    #expect(canGo(Scene.leftBehind(server)) == [200])
  }

  @Test func `a leftover stays when a part of another one that still works would end with it`() {
    // The script of one Session has started a worker of another one, which has a second one.
    func worker(_ pid: Int32, parent: Int32 = 1) -> ProcessRecord {
      .make(
        pid, parent: parent, path: "/opt/bin/worker", cwd: Scene.storefront,
        markers: ["ID": "other"])
    }
    let scene = Scene.leftBehind(
      Self.left(200, "/opt/bin/one"), worker(201, parent: 200), worker(300)
    )
    .with { $0.remember("other", endedAt: Scene.ago(hours: 7)) }

    #expect(Set(scene.findings.map { $0.processes.map(\.pid) }) == [[200], [201, 300]])
    #expect(canGo(scene) == [200, 201, 300])
    let working = scene.with { $0.idle[300] = .busy(since: nil) }
    #expect(canGo(working) == [])
    #expect(
      working.verdict(of: 200)?.reason
        == "Its Session ended 5h 2m ago, but worker runs in it and would end too.")
  }

  @Test func `a process in two findings can go only when both can, whichever comes first`() {
    // An older copy of an MCP server has started a server that nobody needs any more.
    let scene = Scene.session(
      .waiting, active: 5, Rules.mcpServer(200, after: 100), Rules.mcpServer(210, after: 9000),
      .make(201, parent: 200, path: Rules.node, arguments: Rules.dev, cwd: Scene.storefront))
    let findings = scene.findings
    let isCopy =
      "A newer copy of it runs in the same Session, but nobody can tell which one the Session uses."

    #expect(findings.map { $0.processes.map(\.pid) } == [[200, 201], [201]])
    for findings in [findings, findings.reversed()] {
      let profiler = scene.profiler(of: findings)
      let verdicts = [200, 201].map { profiler.profile(of: $0)?.verdict }
      #expect(verdicts.map(\.?.kind) == [.yourCall, .yourCall])
      #expect(verdicts.map(\.?.reason) == [isCopy, isCopy])
    }
  }

  @Test func `what is wrong with a process itself is told before an engine that may end too`() {
    // The older copy has started the engine as well, and the browser uses only the dev server.
    let scene = Scene.session(
      .waiting, active: 5, Rules.mcpServer(200, after: 100), Rules.mcpServer(210, after: 9000),
      .make(201, parent: 200, path: Rules.node, arguments: Rules.dev, cwd: Scene.storefront),
      Scene.browser
    ).serving(below: 200).with { $0.sockets = .connecting([(70, 201)]) }
    let findings = scene.findings

    #expect(findings.map { $0.processes.map(\.pid) } == [[200, 201], [201]])
    for findings in [findings, findings.reversed()] {
      let profiler = scene.profiler(of: findings)
      #expect(
        [200, 201].map { profiler.profile(of: $0)?.verdict.reason } == [
          "A newer copy of it runs in the same Session, but the OpenCode server runs in it and may "
            + "end too, and 2 Sessions run in that.",
          "No work for 3h 2m, but Example Browser is connected to it.",
        ])
    }
  }

  /// All that ends with something counts, whatever finding it is in itself.
  @Test
  func `what the leftover of another Session has started is told of whoever takes that along`() {
    func other(_ pid: Int32, parent: Int32, _ program: ProcessRecord) -> ProcessRecord {
      .make(
        pid, parent: parent, path: program.executablePath, arguments: program.arguments,
        cwd: Scene.storefront, markers: ["ID": "other"])
    }
    func below(_ others: ProcessRecord...) -> Scene {
      Scene.leftBehind(Self.left(200, "/opt/bin/one")).with {
        $0.processes += others
        $0.remember("other", endedAt: Scene.ago(hours: 7))
      }
    }
    let worker = ProcessRecord.make(1, path: "/opt/bin/worker")
    let engine = below(other(201, parent: 200, worker)).serving(below: 201)
    let programs = below(
      other(201, parent: 200, Rules.supervisord), other(202, parent: 201, worker))

    #expect(Set(engine.findings.map { $0.processes.map(\.pid) }) == [[200], [201]])
    #expect(engine.verdict(of: 200)?.reason == Rules.withTwo)
    #expect(Set(programs.findings.map { $0.processes.map(\.pid) }) == [[200], [201, 202]])
    #expect(programs.verdict(of: 200)?.reason == Rules.supervised)
  }

  @Test(arguments: [true, false])
  func `what a Cleanup cannot end cannot go`(canCleanUp: Bool) {
    let scene = Scene(processes: [Rules.example])
    let finding = StaleFinding(
      kind: .ownerlessLeftover, reason: .orphan(formerSession: nil, since: nil), title: "example",
      project: nil, session: nil, processes: [Rules.example.key], memoryBytes: 0,
      canCleanUp: canCleanUp)

    let verdict = scene.profiler(of: [finding]).profile(of: 200)?.verdict

    #expect((verdict?.kind == .canGo) == canCleanUp)
    #expect((verdict == scene.verdict(of: 200)) == !canCleanUp)
  }

  @Test func `a finding is about nothing but what its Cleanup may end`() throws {
    let scene = Scene.leftBehind(
      .make(
        200, path: "/bin/bash", arguments: ["bash", "scripts/backup.sh"], cwd: Scene.storefront,
        rss: 100, markers: Scene.markerOfGone),
      .make(201, parent: 200, path: "/usr/bin/sudo", rss: 1000, user: 0),
      .make(202, parent: 201, path: "/opt/bin/restic", rss: 10_000, user: 0),
      .make(203, parent: 202, path: "/opt/bin/worker", rss: 20))
    let finding = try #require(scene.findings.first)

    #expect(scene.findings.count == 1)
    #expect(finding.processes.map(\.pid) == [200, 203])
    #expect(finding.memoryBytes == 120)
    #expect(
      [200, 201, 202, 203].map { scene.verdict(of: $0)?.kind }
        == [.yourCall, .leaveIt, .leaveIt, .yourCall])
  }

  @Test func `there is none about what only others run`() {
    let scene = Scene.leftBehind(
      .make(200, path: "/usr/bin/sudo", cwd: Scene.storefront, user: 0, markers: ["ID": "gone"]))

    #expect(scene.findings.isEmpty)
    #expect(scene.verdict(of: 200)?.kind == .leaveIt)
  }

  @Test func `what root has run and nobody collects is still told`() {
    let scene = Scene.session(
      .working, .make(200, parent: 100, path: "helper", user: 0, zombie: true))

    #expect(scene.findings.map(\.reason) == [.zombie(parent: 100)])
  }

  // MARK: What is started again

  /// A program that PM2 runs would be back at once. When PM2 ends as well, nobody brings it back.
  @Test func `what PM2 starts again is no reason to keep PM2`() {
    let server = Rules.managed(by: 60)
    let scene = Scene.leftBehind(Rules.leftPM2, server)

    #expect(Set(scene.findings.map { $0.processes.map(\.pid) }) == [[60], [200]])
    #expect(canGo(scene) == [60])
    let kept = scene.with { $0.kept = Rules.keeping(server) }
    #expect(canGo(kept) == [])
    #expect(
      kept.verdict(of: 60)?.reason
        == "Its Session ended 5h 2m ago, but vite runs in it and would end too.")
  }

  @Test func `whatever else speaks against something keeps the PM2 that runs a part of it`() {
    let scene = Rules.partlyManaged
    let comesBack = "Its Session ended 7h 0m ago, but PM2 starts it again."

    #expect(Set(scene.findings.map { $0.processes.map(\.pid) }) == [[60], [200, 300]])
    #expect(canGo(scene) == [60])
    #expect([200, 300].map { scene.verdict(of: $0)?.reason } == [comesBack, comesBack])
    // This is an objection of its own, although PM2 is told first.
    let unwatched = scene.with { $0.idle[300] = .notWatched }
    #expect(canGo(unwatched) == [])
    #expect(unwatched.verdict(of: 300)?.reason == comesBack)
  }

  /// `pm2 start ./start.sh`. macOS does not tell what its own shell was started with, and that
  /// PM2 runs it says nothing about whose it is.
  @Test func `what PM2 runs behind a shell that nobody knows is a finding of its own`() throws {
    let scene = Scene.leftBehind(
      Rules.leftPM2, .make(201, parent: 60, path: "/bin/bash", arguments: ["bash", "start.sh"]),
      Self.left(202, parent: 201, "/opt/bin/worker"))

    #expect(Set(scene.findings.map { $0.processes.map(\.pid) }) == [[60], [202]])
    #expect(
      scene.verdict(of: 60)?.reason
        == "Its Session ended 5h 2m ago, but start.sh runs in it and would end too.")
    #expect(
      scene.verdict(of: 202)?.reason == "Its Session ended 5h 2m ago, but PM2 starts it again.")
    // Whoever wants that one gone is not offered PM2 with it.
    let worker = try #require(scene.findings.first { $0.title == "worker" })
    let dialog = try #require(scene.proposal(for: .findings([FindingReference(worker)])))
    #expect(dialog.signalled == [202])
    #expect(dialog.cautions.map(\.text) == ["It comes back: PM2 starts it again."])
  }

  /// They only hand on what PM2 has told them to run.
  @Test(arguments: [
    "sh", "bash", "zsh", "dash", "ksh", "fish", "pwsh", "npm", "npx", "pnpm", "pnpx", "yarn",
    "bunx", "uv", "uvx",
  ])
  func `PM2 starts something again through any shell and any package runner`(name: String) {
    let runner = ProcessRecord.make(
      61, parent: 60, path: "/opt/bin/\(name)", arguments: [name, "start"])
    let scene = Scene.leftBehind(Rules.pm2, runner, Rules.managed(by: 61))

    #expect(scene.verdict(of: 200)?.reason == "No work for 3h 2m, but PM2 starts it again.")
  }

  @Test(arguments: [Rules.pm2, Rules.leftPM2])
  func `what a server uses that comes back is needed again`(pm2: ProcessRecord) {
    let scene = Scene.leftBehind(
      pm2, Rules.managed(by: 60), Self.left(210, "/opt/bin/redis-server")
    ).with { $0.sockets = .connecting([(200, 210)]) }

    #expect(canGo(scene).isSubset(of: [60]))
    #expect(
      scene.verdict(of: 210)?.reason
        == "Its Session ended 5h 2m ago, but vite is connected to it.")
  }

  // MARK: Who uses whom

  /// A server, a browser that shows a page of it, and a script that drives the browser. Something
  /// else that was left behind has to do with none of them.
  static let chain = Scene.leftBehind(
    Rules.leftServer, Rules.leftBrowser,
    left(220, "/opt/bin/node", ["node", "jobs/check.mjs"]), left(230, "/opt/bin/worker")
  ).with { $0.sockets = .connecting([(210, 200), (220, 210)]) }

  @Test func `things that only use each other can go together`() {
    #expect(canGo(Self.chain) == [200, 210, 220, 230])
  }

  @Test func `when the last of them works, none of those it needs can go`() {
    let scene = Self.chain.with { $0.idle[220] = .busy(since: nil) }

    #expect(canGo(scene) == [230])
    #expect(
      scene.verdict(of: 220)?.reason == "Its Session ended 5h 2m ago, but it is still working.")
    #expect(
      scene.verdict(of: 210)?.reason
        == "Its Session ended 5h 2m ago, but check.mjs is connected to it.")
    #expect(
      scene.verdict(of: 200)?.reason
        == "No work for 3h 2m, but Playwright browser is connected to it.")
  }

  @Test func `nor can they when a person keeps the last of them`() {
    let scene = Self.chain.with {
      $0.kept = Rules.keeping(Self.left(220, "/opt/bin/node", ["node", "jobs/check.mjs"]))
    }

    #expect(canGo(scene) == [230])
    #expect(scene.verdict(of: 220)?.reason == "You chose to keep it.")
  }

  @Test func `two that use each other in a circle can go, and neither when one works`() {
    let scene = Self.chain.with { $0.sockets = .connecting([(210, 200), (200, 210)]) }

    #expect(canGo(scene) == [200, 210, 220, 230])
    #expect(canGo(scene.with { $0.idle[200] = .busy(since: nil) }) == [220, 230])
  }

  /// It was found as well, but nothing ends it, so it goes on without what it uses.
  @Test(arguments: [1, 200])
  func `a client that has to stay does not go together with what it uses`(parent: Int32) throws {
    let client = Self.left(210, parent: parent, Rules.loginwindow)
    let scene = Scene.leftBehind(Rules.leftServer, client).with {
      $0.sockets = .connecting([(210, 200)])
    }

    #expect(canGo(scene).isEmpty)
    #expect(
      scene.verdict(of: 200)?.reason
        == "No work for 3h 2m, but loginwindow is connected to it.")
    let server = try #require(scene.findings.first { $0.kind == .idleDevServer })
    let dialog = try #require(scene.proposal(for: .findings([FindingReference(server)])))
    // One that hangs below the server was found with it.
    let isPart = server.processes.contains(client.key)
    #expect(isPart == (parent == 200))
    #expect(
      dialog.cautions.map(\.text) == ["loginwindow is connected to it."]
        + (isPart ? ["loginwindow runs in it and has to stay, so that part is left alone."] : []))
  }

  /// macOS needs what is between them, so neither that nor the Session ends with the script. That is
  /// no promise.
  @Test func `what an open Session runs in cannot go, whatever is between them`() throws {
    let script = ProcessRecord.make(
      200, path: Rules.node, arguments: ["node", "jobs/import.mjs"], markers: ["ID": "earlier"])
    let scene = Scene.leftBehind(
      script, Self.left(201, parent: 200, Rules.lsd),
      .make(202, parent: 201, path: "/opt/bin/claude")
    ).with { $0.remember("earlier", endedAt: Scene.ago(hours: 5, minutes: 2)) }
    #expect(canGo(scene) == [200])

    let open = scene.with { $0.sessions = [Rules.openSession(202)] }

    #expect(canGo(open).isEmpty)
    #expect(open.verdict(of: 200)?.reason == "The open Session \"Rate limiter\" runs in it.")
    let finding = try #require(open.findings.first { $0.processes.contains(script.key) })
    let dialog = try #require(open.proposal(for: .findings([FindingReference(finding)])))
    #expect(dialog.signalled == [200])
    #expect(
      dialog.text("mayEnd:claude-code:202")
        == "The Session \"Rate limiter\" runs in it and may end too.")
  }

  @Test func `what works for others does not need them, so it is no reason to keep them`() {
    // The browser is connected to the server, and not the other way round.
    let scene = Self.chain.with {
      $0.idle[200] = .idle(since: Scene.ago(minutes: 5), exactly: true)
    }

    // A server that worked five minutes ago is not idle, so it is no finding.
    #expect(canGo(scene) == [210, 220, 230])
  }

  // MARK: Who is connected

  /// A database, two processes of a browser and two programs, and who of them is connected to it.
  static func database(_ sockets: SocketTable) -> Scene {
    Scene(
      processes: [
        .make(200, path: "/opt/bin/postgres"), Scene.browser,
        .make(71, parent: 70, path: Scene.browser.executablePath),
        .make(300, path: "/opt/bin/one"), .make(310, path: "/opt/bin/two"),
      ], sockets: sockets)
  }

  /// The same with one connection of which nobody knows the other end.
  static func database(calledFromThisMac: Bool) -> Scene {
    database(
      SocketTable(
        listeners: [Listener(pid: 200, port: 5432, reach: .network)],
        connections: [
          Connection(
            pid: 200, localPort: 5432, remotePort: 40_000, peerIsThisMac: calledFromThisMac)
        ]))
  }

  static let connected: [Case] = [
    Case(
      "two processes of one program", .inUse, "Example Browser is connected to it.",
      in: database(.connecting([(70, 200), (71, 200)]))),
    Case(
      "two programs", .inUse, "one and two are connected to it.",
      in: database(.connecting([(310, 200), (300, 200)]))),
    Case(
      "three programs, one of them twice", .inUse,
      "Example Browser and 2 others are connected to it.",
      in: database(.connecting([(300, 200), (70, 200), (310, 200), (71, 200)]))),
    Case(
      "somebody on this Mac who was not found", .inUse,
      "Something on this Mac is connected to it.", in: database(calledFromThisMac: true)),
    Case(
      "somebody in the network", .inUse, "Something outside this Mac is connected to it.",
      in: database(calledFromThisMac: false)),
  ]

  @Test(arguments: connected)
  func `whoever is connected is told by name, each program once`(row: Case) {
    let verdict = row.scene.verdict(of: row.pid)

    #expect(verdict?.kind == row.kind)
    #expect(verdict?.reason == row.reason)
  }
}
