import AAMCore
import Foundation
import Testing

/// What there is to know about one process, in the words the app and the command line tool share.
struct ProcessFactsTests {
  typealias Scene = VerdictScene

  static let english = Locale(identifier: "en_US")
  static let server = ProcessRecord.make(
    200, parent: 100, path: "/opt/bin/example-server", cwd: "/work/storefront/web",
    footprint: 400_000_000, startedAfter: 499 * 3600)

  /// The facts about a process by what they are called.
  static func facts(about pid: Int32, in scene: Scene) throws -> [String: String] {
    let facts = try list(about: pid, in: scene)
    return Dictionary(uniqueKeysWithValues: facts.map { ($0.label, $0.text) })
  }

  static func list(about pid: Int32, in scene: Scene) throws -> [ProcessFact] {
    let profiles = scene.profiler.profiles()
    let profile = try #require(profiles.first { $0.process.pid == pid })
    return profile.facts(among: profiles, in: scene.reading.tree, now: Scene.now, locale: english)
  }

  @Test func `they come in a fixed order, and one nobody knows is left out`() throws {
    let scene = Scene.session(.idle, active: 2, Self.server)

    #expect(
      try Self.list(about: 200, in: scene).map(\.label) == [
        "Belongs to", "Started by", "Started", "Idle", "CPU", "Memory", "Disk", "Ports",
        "Connected to", "File", "Working directory",
      ])
  }

  @Test func `whose it is, who has started it and when`() throws {
    let facts = try Self.facts(about: 200, in: .session(.idle, active: 2, Self.server))

    #expect(facts["Belongs to"] == "Session \"Checkout redesign\" in storefront")
    #expect(facts["Started by"] == "Claude Code, zsh, Example Terminal")
    #expect(facts["Started"] == "1h 0m ago")
    #expect(facts["File"] == "/opt/bin/example-server")
    #expect(facts["Working directory"] == "/work/storefront/web")
  }

  static let owners: [(Belonging, String)] = [
    (.engine(.openCode), "OpenCode, for several Sessions"),
    (.project(Project(root: "/work/alpha")), "Project alpha"),
    (.application("Example Browser"), "Example Browser"),
    (.backgroundItem("com.example.sync"), "Background item com.example.sync"),
    (.macOS, "macOS"), (.otherUser(0), "root"), (.otherUser(502), "Another user"),
    (.unknown, "Nobody known"),
  ]

  @Test(arguments: owners)
  func `whose it is can be something else than a Session`(belonging: Belonging, text: String) {
    #expect(belonging.text == text)
  }

  @Test func `what nobody watched is not called idle`() throws {
    func idle(_ time: IdleTime) throws -> String? {
      try Self.facts(
        about: 200, in: .session(.idle, active: 2, Self.server).with { $0.idle = [200: time] })[
          "Idle"]
    }

    #expect(try idle(.notWatched) == "Nobody has watched it")
    #expect(try idle(.busy(since: nil)) == "busy")
    #expect(try idle(.busy(since: Scene.ago(hours: 5, minutes: 12))) == "busy for 5h 12m")
    #expect(try idle(.idle(since: Scene.ago(hours: 3), exactly: true)) == "3h 0m")
    #expect(try idle(.idle(since: Scene.ago(hours: 3), exactly: false)) == "≥ 3h 0m")
  }

  // MARK: What it takes

  @Test func `what finished children used is told apart from its own work`() throws {
    func facts(_ usage: ProcessUsage) throws -> [String: String] {
      let children = ProcessRecord.make(
        200, parent: 100, path: "/opt/bin/example-server", cpu: .seconds(usage.ownPercent / 100),
        collected: .seconds(usage.collectedPercent / 100),
        disk: DiskBytes(
          read: UInt64(usage.readPerSecond), written: UInt64(usage.writtenPerSecond)),
        startedAfter: 499 * 3600)
      let before = ProcessRecord.make(
        200, parent: 100, path: "/opt/bin/example-server", disk: .zero, startedAfter: 499 * 3600)
      return try Self.facts(
        about: 200,
        in: .session(.idle, active: 2, children).with {
          $0.usage = Usage(
            previous: Snapshot(
              takenAt: Scene.now.addingTimeInterval(-1),
              processes: [Scene.terminal, Scene.shell, Scene.window, before]),
            current: Snapshot(
              takenAt: Scene.now, processes: [Scene.terminal, Scene.shell, Scene.window, children]),
            cores: 16)
        })
    }

    #expect(try facts(ProcessUsage(ownPercent: 42))["CPU"] == "42.0 %")
    #expect(
      try facts(ProcessUsage(ownPercent: 42, collectedPercent: 9.1))["CPU"]
        == "42.0 %, and 9.1 % by children that have finished")
    #expect(try facts(ProcessUsage(readPerSecond: 40_000, writtenPerSecond: 50_000))["Disk"] == "–")
    #expect(
      try facts(ProcessUsage(readPerSecond: 20_000_000, writtenPerSecond: 164_000_000))["Disk"]
        == "20 MB/s read, 164 MB/s written")
  }

  @Test func `memory says what comes with it, and what it is not`() throws {
    let child = ProcessRecord.make(
      201, parent: 200, path: "/opt/bin/example-worker", footprint: 100_000_000)
    let alone = try Self.facts(about: 200, in: .session(.idle, active: 2, Self.server))
    let withChild = try Self.facts(about: 200, in: .session(.idle, active: 2, Self.server, child))
    let sharing = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/example-server", rss: 2_500_000_000,
      footprint: 400_000_000)
    let foreign = ProcessRecord.make(
      300, path: "/usr/libexec/exampled", rss: 40_000_000, user: 0)

    #expect(alone["Memory"] == Format.memory(400_000_000))
    #expect(
      withChild["Memory"]
        == "\(Format.memory(400_000_000)), \(Format.memory(500_000_000)) with what it started")
    #expect(
      try Self.facts(about: 200, in: .session(.idle, active: 2, sharing))["Memory"]
        == "\(Format.memory(400_000_000)) and \(Format.memory(2_100_000_000)) "
        + "it shares or can give back")
    // Nobody but its user is told what it holds alone.
    #expect(
      try Self.facts(about: 300, in: .session(.idle, active: 2, foreign))["Memory"]
        == "\(Format.memory(40_000_000)), with what it shares")
  }

  /// Whatever runs has used something, so without anything it was never measured.
  @Test func `what nobody could measure is not told as nothing`() throws {
    let stranger = ProcessRecord.make(300, path: "/usr/libexec/exampled", rss: 0, user: 0)
    let zombie = ProcessRecord.make(301, parent: 200, path: "example-worker", zombie: true)
    let scene = Scene.session(.idle, active: 2, Self.server, stranger, zombie)

    #expect(try Self.facts(about: 300, in: scene)["CPU"] == "macOS does not say")
    #expect(try Self.facts(about: 300, in: scene)["Memory"] == "macOS does not say")
    #expect(try Self.facts(about: 300, in: scene)["Disk"] == "macOS does not say")
    // It has given its memory back.
    #expect(try Self.facts(about: 301, in: scene)["CPU"] == "0.0 %")
    #expect(try Self.facts(about: 301, in: scene)["Memory"]?.hasPrefix(Format.memory(0)) == true)
  }

  /// Whatever has lost its parent hangs below launchd, which has not started it.
  @Test func `launchd does not answer for the memory of the whole Mac`() throws {
    let launchd = ProcessRecord.make(1, parent: 0, path: "/sbin/launchd", rss: 30_000_000, user: 0)
    let scene = Scene.session(.idle, active: 2, launchd, Self.server)

    #expect(
      try Self.facts(about: 1, in: scene)["Memory"]
        == "\(Format.memory(30_000_000)), with what it shares")
  }

  @Test func `a process that grew says from how much and since when`() throws {
    let grown = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/example-server", footprint: 9_000_000_000)
    let settled = Memory.Settled(bytes: 2_000_000_000, at: Scene.ago(hours: 5, minutes: 12))
    let reading = Scene.session(.idle, active: 2, grown).reading
    var memory = Memory.empty
    memory.activity[grown.key] = Memory.Activity(
      lastBusyAt: Scene.now, isExact: true, settled: settled)
    let profiles = ProcessProfiler(
      reading: reading, usage: Usage([:]), memory: memory, findings: [], facts: MachineFacts(),
      planner: CleanupPlanner(ownUser: 501, protected: []), now: Scene.now
    ).profiles()

    let facts = try #require(profiles.first { $0.process.pid == 200 })
      .facts(among: profiles, in: reading.tree, now: Scene.now, locale: Self.english)

    #expect(
      facts.first { $0.label == "Memory" }?.text
        == "\(Format.memory(9_000_000_000)), up from \(Format.memory(2_000_000_000)) 5h 12m ago")
  }

  // MARK: Who uses it

  @Test func `ports and whoever is connected are named`() throws {
    let scene = Scene.session(.idle, active: 2, Self.server, Scene.browser).with {
      $0.sockets = SocketTable(
        listeners: [
          Listener(pid: 200, port: 3000, reach: .thisMac),
          Listener(pid: 200, port: 8080, reach: .network),
        ],
        connections: [
          Connection(pid: 70, localPort: 50_000, remotePort: 3000, peerIsThisMac: true),
          Connection(pid: 200, localPort: 3000, remotePort: 50_000, peerIsThisMac: true),
          Connection(pid: 200, localPort: 50_001, remotePort: 443, peerIsThisMac: false),
        ])
    }

    let facts = try Self.facts(about: 200, in: scene)

    #expect(facts["Ports"] == "3000 (This Mac, 1 connected), 8080 (Network)")
    #expect(facts["Connected to"] == "Example Browser, something outside this Mac")
  }

  @Test func `nobody is connected only when that is known`() throws {
    let scene = Scene.session(.idle, active: 2, Self.server)

    #expect(try Self.facts(about: 200, in: scene)["Connected to"] == "Nobody")
    #expect(try Self.facts(about: 200, in: scene)["Ports"] == "–")
    let unread = try Self.facts(about: 200, in: scene.with { $0.sockets = nil })
    #expect(unread["Connected to"] == "macOS does not say")
    #expect(unread["Ports"] == "macOS does not say")
  }

  @Test func `a virtual machine tells which commands use it`() throws {
    let scene = ProcessProfileTests.commands(using: "Docker Desktop")

    #expect(
      try Self.facts(about: 200, in: scene)["Used right now by"]
        == "docker-compose, docker, docker build in storefront, docker exec")
  }

  // MARK: Where it comes from

  static let signers: [(CodeSigner, String)] = [
    (.apple, "Apple"),
    (.developer(name: "Example Inc.", team: "ABCDE12345"), "Example Inc."),
    (.localOnly, "Whoever built it. Nobody vouches for who that was"),
    (.unsigned, "Nobody"),
    (.invalid(status: -67061), "Not valid: the file is not what was signed"),
    (.unreadable, "Its file is gone or may not be read"),
  ]

  @Test(arguments: signers)
  func `who signed it is told with what that is worth`(signer: CodeSigner, text: String) throws {
    let scene = Scene.session(.idle, active: 2, Self.server).with {
      $0.signatures = ["/opt/bin/example-server": CodeSignature(signer: signer, identifier: nil)]
    }

    #expect(try Self.facts(about: 200, in: scene)["Signed by"] == text)
  }

  @Test func `what starts by itself says under which name, and what is odd is told last`() throws {
    let example = VerdictRulesTests.example
    let scene = Scene(
      processes: [example], launch: Scene.item(),
      oddities: [
        Oddity(
          id: "1", kind: .unsigned, subject: "example", explanation: "Nobody has signed it.",
          process: example.key)
      ])

    let facts = try Self.list(about: 200, in: scene)

    #expect(
      facts.suffix(2).map { [$0.label, $0.text] } == [
        [
          "Starts by itself",
          "com.example.sync, /Users/me/Library/LaunchAgents/com.example.sync.plist",
        ],
        ["Worth a look", "Nobody has signed it."],
      ])
  }

  /// A command line can hold anything, a password as well.
  @Test func `nothing of the command line is among them, be it only the path of a script`() throws {
    let script = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/python3",
      arguments: ["python3", "/work/storefront/jobs/train.py", "--token", "secret-value"])

    let facts = try Self.list(about: 200, in: .session(.idle, active: 2, script))

    #expect(!facts.isEmpty)
    #expect(!facts.contains { $0.text.contains("secret-value") || $0.text.contains("/jobs/") })
  }
}
