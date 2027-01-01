import AAMCore
import Foundation
import Testing

/// What there is to know about one process, in the words the app and the command line tool share.
struct ProcessFactsTests {
  typealias Scene = VerdictScene

  static let english = Locale(identifier: "en_US")
  /// A clock that is the same wherever the tests run. `Scene.now` is 4:00 on 5 February.
  static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }()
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

  @Test func `whose it is, who has started it and where it is`() throws {
    let facts = try Self.facts(about: 200, in: .session(.idle, active: 2, Self.server))

    #expect(facts["Belongs to"] == "Session \"Checkout redesign\" in storefront")
    #expect(facts["Started by"] == "Claude Code, zsh, Example Terminal")
    #expect(facts["File"] == "/opt/bin/example-server")
    #expect(facts["Working directory"] == "/work/storefront/web")
  }

  static let started: [(hours: Double, text: String)] = [
    (1, "Today 3:00, 1h 0m ago"), (7, "Yesterday 21:00, 7h 0m ago"),
    (500, "15 Jan 8:00, 20d 20h ago"),
  ]

  /// The day by itself says nothing about a program that began in the night.
  @Test(arguments: started)
  func `when it started is told by the clock and by how long ago that was`(
    hours: Double, text: String
  ) throws {
    let process = ProcessRecord.make(
      200, path: "/opt/bin/example-server", startedAfter: (500 - hours) * 3600)

    let facts = ProcessProfile(process).facts(
      among: [], in: ProcessTree([process]), now: Scene.now, calendar: Self.calendar,
      locale: Locale(identifier: "cs_CZ"))

    #expect(facts.first { $0.label == "Started" }?.text == text)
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

  /// The line of the table counts what it started, and so does the Verdict. Without a word about
  /// that, they would say that it works, and the fact below them that it is idle.
  @Test func `how idle it is with what it started is told as well, when that is less`() throws {
    let child = ProcessRecord.make(201, parent: 200, path: "/opt/bin/example-worker")
    func idle(_ own: IdleTime, below: IdleTime) throws -> String? {
      let scene = Scene.session(.idle, active: 2, Self.server, child)
      return try Self.facts(about: 200, in: scene.with { $0.idle = [200: own, 201: below] })["Idle"]
    }
    let early = IdleTime.idle(since: Scene.ago(hours: 3), exactly: true)
    let late = IdleTime.idle(since: Scene.ago(minutes: 11), exactly: true)
    let long = IdleTime.busy(since: Scene.ago(hours: 3, minutes: 40))
    let short = IdleTime.busy(since: Scene.ago(hours: 1))

    #expect(try idle(early, below: late) == "3h 0m, 11m with what it started")
    #expect(try idle(late, below: long) == "11m, busy for 3h 40m with what it started")
    #expect(try idle(late, below: .busy(since: nil)) == "11m, busy with what it started")
    // One of them has worked all the time.
    #expect(
      try idle(short, below: long) == "busy for 1h 0m, busy for 3h 40m with what it started")
    #expect(
      try idle(.busy(since: nil), below: long) == "busy, busy for 3h 40m with what it started")
    #expect(
      try idle(.notWatched, below: late) == "Nobody has watched it, 11m with what it started")
    // Nothing that it started has done anything later.
    #expect(try idle(late, below: early) == "11m")
    #expect(try idle(early, below: early) == "3h 0m")
    #expect(try idle(early, below: .notWatched) == "3h 0m")
    #expect(try idle(long, below: short) == "busy for 3h 40m")
    #expect(try idle(long, below: .busy(since: nil)) == "busy for 3h 40m")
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

  /// What both the machine and the program around it have written is resident twice.
  @Test func `a virtual machine is not said to share what macOS counts twice`() throws {
    let machine = ProcessRecord.make(
      200, path: BelongingTests.machine.executablePath, rss: 24_000_000_000,
      footprint: 16_000_000_000)

    #expect(
      try Self.facts(about: 200, in: Scene(processes: [machine]))["Memory"]
        == Format.memory(16_000_000_000))
  }

  /// The guest has its memory from the program around the machine. Docker Desktop shares it with the
  /// machine, and then nobody is said to hold it.
  @Test func `a virtual machine says how much there is besides what it holds`() throws {
    let machine = ProcessRecord.make(
      200, path: ProposalOfMachineTests.engines[0], rss: 10_160_000_000, footprint: 80_000_000)

    #expect(
      try Self.facts(about: 200, in: Scene(processes: [machine]))["Memory"]
        == "\(Format.memory(80_000_000)) and \(Format.memory(10_000_000_000)) "
        + "it shares or can give back")
  }

  /// macOS runs that in a process of its own.
  @Test func `a program that only holds a machine has its memory like any other`() throws {
    let vfkit = ProcessRecord.make(
      200, path: "/opt/bin/vfkit", rss: 3_000_000_000, footprint: 1_000_000_000)

    #expect(
      try Self.facts(about: 200, in: Scene(processes: [vfkit]))["Memory"]
        == "\(Format.memory(1_000_000_000)) and \(Format.memory(2_000_000_000)) "
        + "it shares or can give back")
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
  @Test func `launchd does not answer for the whole Mac`() throws {
    let launchd = ProcessRecord.make(1, parent: 0, path: "/sbin/launchd", rss: 30_000_000, user: 0)
    let scene = Scene.session(.idle, active: 2, launchd, Self.server)

    #expect(
      try Self.facts(about: 1, in: scene)["Memory"]
        == "\(Format.memory(30_000_000)), with what it shares")
    #expect(try Self.facts(about: 1, in: scene)["Idle"] == "Nobody has watched it")
  }

  @Test func `a process that grew says from how much and since when`() throws {
    let grown = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/example-server", footprint: 9_000_000_000)
    let settled = Memory.Settled(bytes: 2_000_000_000, at: Scene.ago(hours: 5, minutes: 12))
    let reading = Scene.session(.idle, active: 2, grown).reading
    var watched = Memory.empty
    watched.activity[grown.key] = Memory.Activity(
      lastBusyAt: Scene.now, isExact: true, settled: settled)
    let profiles = ProcessProfiler(
      reading: reading, usage: Usage([:]), memory: watched, findings: [], facts: MachineFacts(),
      planner: CleanupPlanner(ownUser: 501, protected: []), now: Scene.now
    ).profiles()

    let facts = try #require(profiles.first { $0.process.pid == 200 })
      .facts(among: profiles, in: reading.tree, now: Scene.now, locale: Self.english)

    let memory = try #require(facts.first { $0.label == "Memory" })
    #expect(
      memory.text
        == "\(Format.memory(9_000_000_000)), up from \(Format.memory(2_000_000_000)) 5h 12m ago")
    #expect(
      memory.note
        == "A program that keeps growing may have a leak. Restarting it frees the memory.")
    #expect(facts.count { $0.note != nil } == 1)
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

  /// Until the file was read nobody knows who signed it. A person who looks for that would take a
  /// missing line for nobody.
  @Test func `a signature that may still come is said to be read`() throws {
    func labels(_ path: String, isReading: Bool) -> [String] {
      let process = ProcessRecord.make(200, path: path)
      return ProcessProfile(process).facts(
        among: [], in: ProcessTree([process]), now: Scene.now, isReadingSignatures: isReading
      )
      .filter { $0.label == "Signed by" }.map(\.text)
    }

    #expect(labels("/opt/bin/example-server", isReading: true) == ["Being read…"])
    #expect(labels("/opt/bin/example-server", isReading: false) == [])
    // Of a process that has ended nobody knows the file.
    #expect(labels("example-worker", isReading: true) == [])
  }

  @Test func `what nobody knows says at least who has made it`() throws {
    let unknown = "Nothing is known about this program."
    func text(_ signer: CodeSigner?) -> String {
      ProcessProfile(
        Self.server, signature: signer.map { CodeSignature(signer: $0, identifier: nil) }
      ).whatItIs
    }

    #expect(text(nil) == unknown)
    #expect(text(.apple) == "\(unknown) Apple signed it.")
    #expect(
      text(.developer(name: "Example Inc.", team: "ABCDE12345"))
        == "\(unknown) Example Inc. signed it.")
    for signer in [CodeSigner.localOnly, .unsigned, .invalid(status: 1), .unreadable] {
      #expect(text(signer) == unknown)
    }
    #expect(
      ProcessProfile(
        Self.server, summary: "Serves examples.",
        signature: CodeSignature(signer: .apple, identifier: nil)
      ).whatItIs == "Serves examples.")
  }

  @Test func `what starts by itself says under which name and from which file`() throws {
    let scene = Scene(processes: [VerdictRulesTests.example], launch: Scene.item())

    #expect(
      try Self.facts(about: 200, in: scene)["Starts by itself"]
        == "com.example.sync, /Users/me/Library/LaunchAgents/com.example.sync.plist")
  }

  /// They have a place of their own, wherever these are shown.
  @Test func `what is odd is not among them`() throws {
    let example = VerdictRulesTests.example
    let scene = Scene(
      processes: [example],
      oddities: [
        Oddity(
          id: "1", kind: .unsigned, subject: "example", explanation: "Nobody has signed it.",
          process: example.key)
      ])

    #expect(try !Self.list(about: 200, in: scene).contains { $0.text.contains("signed it") })
  }

  /// The column of the inspector is narrow, and "640" on one line with "MB" on the next is hard to
  /// read. A path is left as it is, because people copy it.
  @Test func `where a fact takes two lines, none ends inside of an amount`() {
    func lines(_ label: String, _ text: String) -> [String] {
      ProcessFact(label, text, isAmount: true).wrappingText.split(separator: " ").map {
        String($0).replacing("\u{a0}", with: "_").replacing("\u{2060}", with: "")
      }
    }

    #expect(
      lines("Memory", "2,69 GB, up from 640 MB 5h 2m ago") == [
        "2,69_GB,", "up", "from", "640_MB", "5h_2m", "ago",
      ])
    #expect(
      lines("Disk", "0,4 MB/s read, 0 MB/s written") == ["0,4_MB/s", "read,", "0_MB/s", "written"])
    #expect(lines("Started", "Today 16:41, 2d 6h ago") == ["Today", "16:41,", "2d_6h", "ago"])
    #expect(
      lines("Idle", "9h 0m, ≥ 3h 5m with what it started") == [
        "9h_0m,", "≥_3h_5m", "with", "what", "it", "started",
      ])
    #expect(lines("CPU", "4 %, 12.5 % of it") == ["4_%,", "12.5_%", "of", "it"])
    // A line can end after a slash, but not in the middle of a unit.
    #expect(ProcessFact("Disk", "1 MB/s", isAmount: true).wrappingText == "1\u{a0}MB/\u{2060}s")
    #expect(ProcessFact("File", "/work/5 MB/s").wrappingText == "/work/5 MB/s")
  }

  /// A line can end after a slash. So it would after the first one of a path that begins on it.
  @Test func `where a fact takes two lines, a path after other words begins one of them`() {
    func text(_ label: String, _ text: String) -> String { ProcessFact(label, text).wrappingText }

    #expect(
      text("Starts by itself", "com.example.sync, /Library/LaunchAgents/com.example.sync.plist")
        == "com.example.sync,\n/Library/LaunchAgents/com.example.sync.plist")
    #expect(
      text("Starts by itself", "com.example.sync, ~/Library/LaunchAgents/com.example.sync.plist")
        == "com.example.sync,\n~/Library/LaunchAgents/com.example.sync.plist")
    #expect(text("File", "/work/one, two/three") == "/work/one, two/three")
    #expect(text("Started by", "npm, zsh") == "npm, zsh")
  }

  @Test func `the amounts are among those that keep together`() throws {
    let facts = try Self.list(about: 210, in: Scene.checkout)

    #expect(
      facts.filter(\.isAmount).map(\.label) == ["Started", "Idle", "CPU", "Memory", "Disk"])
  }

  @Test func `a path in the home folder of the person is short`() throws {
    let process = ProcessRecord.make(
      200, path: "/Users/me/bin/example", cwd: "/Users/me", startedAfter: 499 * 3600)
    func paths(_ home: String?) -> [String] {
      ProcessProfile(process).facts(
        among: [], in: ProcessTree([process]), now: Scene.now, home: home
      )
      .filter { ["File", "Working directory"].contains($0.label) }.map(\.text)
    }

    #expect(paths("/Users/me") == ["~/bin/example", "~"])
    #expect(paths("/Users/me/") == ["~/bin/example", "~"])
    // Its name only begins the same.
    #expect(paths("/Users/me/bin/ex") == ["/Users/me/bin/example", "/Users/me"])
    #expect(paths(nil) == ["/Users/me/bin/example", "/Users/me"])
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
