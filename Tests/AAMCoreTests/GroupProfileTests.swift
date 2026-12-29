import AAMCore
import Foundation
import Testing

/// What a row says about a group besides how much it takes: whose it is, and the one thing that
/// matters most about it.
struct GroupProfileTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let gigabyte: UInt64 = 1 << 30

  static func profiler(of scene: Scene) -> GroupProfiler {
    let look = scene.look
    return GroupProfiler(
      profiles: scene.profiler.profiles(), inventory: look.reading.inventory,
      findings: look.findings, now: Scene.now)
  }

  /// What is said about the group a process is in.
  static func profile(
    _ scene: Scene, of pid: Int32 = 200, by resource: Resource = .memory
  ) throws -> GroupProfile {
    try profiler(of: scene).profile(of: group(scene, of: pid), by: resource)
  }

  static func group(_ scene: Scene, of pid: Int32) throws -> LoadGroup {
    try #require(scene.look.groups.first { $0.processes.contains { $0.pid == pid } })
  }

  static func example(
    _ pid: Int32 = 200, parent: Int32 = 1, _ name: String = "example", cwd: String? = nil,
    megabytes: UInt64 = 0, user: UInt32 = 501
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/\(name)", cwd: cwd, footprint: megabytes << 20,
      user: user)
  }

  // MARK: Whose it is

  struct Case: Sendable, CustomTestStringConvertible {
    let owner: String
    let testDescription: String
    let pid: Int32
    let scene: Scene

    init(_ what: String, _ owner: String, of pid: Int32 = 200, in scene: Scene) {
      testDescription = what
      self.owner = owner
      self.pid = pid
      self.scene = scene
    }
  }

  static let browserPages = Scene(processes: [Rules.webContent]).with {
    $0.inducedLoad = [
      BelongingTests.load(
        .webContent(application: "com.example.browser"), of: "Example Browser", Rules.webContent)
    ]
  }

  static let owners: [Case] = [
    Case("a Session", "Claude Code in storefront", of: 100, in: .session(.working)),
    Case(
      "what the windows of a Harness share", "Shared service",
      in: Rules.engine(runs: 2)),
    Case(
      "a server of a Harness that a person has started", "Part of OpenCode",
      in: Scene(
        processes: [example(200, "opencode")],
        engines: [Engine(root: example().key, harness: .openCode, comesBack: false)])),
    Case("an application", "Application", of: 70, in: Scene(processes: [Scene.browser])),
    Case(
      "an application that runs from the folder of a Project", "Application in storefront",
      in: .session(
        .working,
        .make(
          200, path: "/work/storefront/build/Shop.app/Contents/MacOS/Shop", cwd: Scene.storefront))
    ),
    Case(
      "a program of macOS, whoever runs it", "Part of macOS",
      in: Scene(processes: [
        .make(200, path: "/usr/libexec/exampled", user: 0),
        .make(201, path: "/usr/libexec/exampled"),
      ])),
    Case(
      "a program in the folder of a Project", "Project storefront",
      in: .session(.working, example(cwd: Scene.storefront))),
    Case(
      "what a Session has left behind", "Its Session ended 5h 2m ago",
      in: .leftBehind(Rules.left)),
    Case(
      "several things one Session has left behind", "Its Session ended 5h 2m ago",
      in: .leftBehind(
        .make(200, path: "/opt/bin/example", markers: Scene.markerOfGone),
        .make(201, path: "/opt/bin/example", markers: Scene.markerOfGone))),
    Case(
      "a tool somebody uses in a terminal", "Started by Example Terminal",
      in: Scene(processes: [Scene.terminal, Scene.shell, example(parent: 90)])),
    Case(
      "the virtual machine of an application", "Part of Docker Desktop",
      in: BelongingTests.machine(of: "Docker Desktop")),
    Case("the pages of an application", "Part of Example Browser", in: browserPages),
    Case(
      "a background item", "Background item com.example.sync",
      in: Scene(processes: [example()], launch: Scene.item())),
    Case(
      "a program of the administrator", "Runs as root", in: Scene(processes: [example(user: 0)])),
    Case(
      "a program of somebody else", "Runs as another user",
      in: Scene(processes: [example(user: 502)])),
    Case(
      "a program nobody knows more about", "Not from a Session", in: Scene(processes: [example()])),
    Case(
      "programs of one name that belong to different things", "Not from a Session",
      in: Scene(processes: [Scene.terminal, Scene.shell, example(parent: 90), example(201)])),
  ]

  @Test(arguments: owners)
  func `it is told whose it is`(_ given: Case) throws {
    #expect(try Self.profile(given.scene, of: given.pid).owner == given.owner)
  }

  @Test func `things several Sessions have left behind belong to none of them`() throws {
    let scene = Scene(processes: [
      .make(200, path: "/opt/bin/example", markers: ["ID": "gone"]),
      .make(201, path: "/opt/bin/example", markers: ["ID": "other"]),
    ]).with {
      $0.remember("gone", endedAt: Scene.ago(hours: 5))
      $0.remember("other", endedAt: Scene.ago(hours: 7))
    }

    #expect(try Self.profile(scene).owner == "Its Sessions have ended")
  }

  /// The Session of one of them has ended. That of the other cannot be told and may go on.
  @Test func `a group is no leftover while one of its processes may be none`() throws {
    let scene = Scene.leftBehind(
      .make(200, path: "/opt/bin/example", markers: Scene.markerOfGone),
      .make(201, path: "/opt/bin/example", cwd: Scene.storefront, markers: ["ID": "unread"])
    ).with { $0.unknownMarkers = ["ID": ["unread"]] }

    #expect(scene.findings.flatMap(\.processes).map(\.pid) == [200])
    #expect(try Self.profile(scene).text == "Project storefront · 2 processes")
  }

  /// The first look has the groups and knows no more yet.
  @Test func `of a look that has asked for nothing the group itself is told`() {
    let session = SessionID(harness: .codex, value: "a")
    let project = Project(root: Scene.storefront)
    let profiler = GroupProfiler(
      profiles: [], inventory: Reading.of([]).inventory, findings: [], now: Scene.now)
    func owner(_ kind: LoadGroup.Kind, in project: Project? = nil) -> String {
      let group = LoadGroup(
        id: "x", title: "x", kind: kind, project: project, cpuPercent: 0, memoryBytes: 0,
        processes: [Self.example().key])
      #expect(profiler.profile(of: group, by: .cpu).verdict == nil)
      #expect(profiler.profile(of: group, by: .cpu).fact == "1 process")
      return profiler.profile(of: group, by: .cpu).owner
    }

    #expect(owner(.session(session), in: project) == "Codex in storefront")
    #expect(owner(.program, in: project) == "Project storefront")
    #expect(owner(.application) == "Application")
    #expect(owner(.program) == "Not from a Session")
  }

  // MARK: What matters most about it

  /// A group of processes that used so much CPU, in percent of one core.
  static func busy(_ scene: Scene, _ percent: [Int32: Double]) -> Scene {
    scene.with { scene in
      scene.usage = Usage(
        Dictionary(
          uniqueKeysWithValues: scene.processes.map { ($0.key, percent[$0.pid] ?? 0) }))
    }
  }

  static let tests = Scene.session(
    .working, example(200, parent: 100, "vitest", megabytes: 900),
    example(201, parent: 200, "vitest"), example(202, parent: 100, "esbuild"))

  @Test func `a group says how many processes it has, and which program is most of it`() throws {
    let scene = Self.busy(Self.tests, [100: 5, 200: 40, 201: 60, 202: 90])
    let even = Self.busy(Self.tests, [100: 5, 200: 40, 201: 45, 202: 80])

    #expect(try Self.profile(scene, by: .cpu).fact == "4 processes, most of it vitest")
    // Exactly one half is not most of it.
    #expect(try Self.profile(even, by: .cpu).fact == "4 processes")
    #expect(try Self.profile(scene, by: .disk).fact == "4 processes")
    #expect(
      try Self.profile(scene, by: .cpu).text
        == "Claude Code in storefront · 4 processes, most of it vitest")
  }

  @Test func `a name that is there already is not said again`() throws {
    let harness = Self.busy(Self.tests, [100: 90])
    let browser = Self.busy(
      Scene(processes: [Scene.browser, ProposalOfGroupTests.helper]), [70: 50])
    let alone = Self.busy(Scene(processes: [Self.example()]), [200: 50])
    let simulator = Self.busy(CleanupChoicesTests.simulator("X"), [200: 50])

    #expect(try Self.profile(harness, by: .cpu).fact == "4 processes")
    #expect(try Self.profile(browser, of: 70, by: .cpu).fact == "2 processes")
    #expect(try Self.profile(alone, by: .cpu).fact == "1 process")
    // Its name is not there. But a single process is all of it anyway.
    #expect(try Self.profile(simulator, by: .cpu).text == "Part of Simulator · 1 process")
  }

  @Test func `work without a break is told from an hour on, when it is most of the load`() throws {
    func fact(hours: Double, by resource: Resource = .cpu, _ percent: [Int32: Double]? = nil)
      throws -> String
    {
      let scene = Self.busy(Self.tests, percent ?? [100: 5, 200: 90])
        .with { $0.idle[200] = .busy(since: Scene.ago(hours: hours)) }
      return try Self.profile(scene, by: resource).fact
    }

    #expect(try fact(hours: 5.2) == "working without a break for 5h 12m")
    #expect(try fact(hours: 1) == "working without a break for 1h 0m")
    #expect(try fact(hours: 0.9) == "4 processes, most of it vitest")
    #expect(try fact(hours: 5, [100: 5, 200: 40, 202: 90]) == "4 processes, most of it esbuild")
    // The one that works without a break is the heaviest here, and less than half of it.
    #expect(
      try fact(hours: 5, [100: 5, 200: 40, 201: 30, 202: 30]) == "4 processes, most of it vitest")
    #expect(try fact(hours: 5, by: .memory) == "4 processes, most of it vitest")
  }

  @Test func `memory that has grown is told with both sizes and since when`() {
    let grown = LoadGroup.Growth(
      program: Program(name: "next-server", recordedName: "next-server"),
      memory: MemoryGrowth(
        from: 2 * Self.gigabyte, to: 17 * Self.gigabyte,
        since: Scene.ago(hours: 5, minutes: 12)))
    func fact(_ count: Int32, by resource: Resource = .memory) -> String {
      Self.profiler(of: Scene()).profile(
        of: LoadGroup(
          id: "x", title: "x", kind: .program, project: nil, cpuPercent: 0, memoryBytes: 0,
          processes: (0..<count).map { Self.example(200 + $0).key }, growth: grown),
        by: resource
      ).fact
    }

    #expect(fact(3) == "next-server grew from 2 GB to 17 GB in 5h 12m")
    #expect(fact(1) == "grew from 2 GB to 17 GB in 5h 12m")
    #expect(fact(3, by: .cpu) == "3 processes")
  }

  /// What uses it says nothing about why it holds so much, and stands in the other lists.
  @Test func `a virtual machine that has grown says so among those that hold the most memory`()
    throws
  {
    let scene = ProcessProfileTests.commands(using: "Docker Desktop")
    let machine = try Self.group(scene, of: 200)
    let grown = LoadGroup(
      id: machine.id, title: machine.title, kind: machine.kind, project: machine.project,
      cpuPercent: machine.cpuPercent, memoryBytes: machine.memoryBytes,
      processes: machine.processes,
      growth: LoadGroup.Growth(
        program: Program(name: "Docker Desktop", recordedName: "Docker Desktop"),
        memory: MemoryGrowth(
          from: 3 * Self.gigabyte, to: 16 * Self.gigabyte, since: Scene.ago(hours: 5))))
    func fact(by resource: Resource) -> String {
      Self.profiler(of: scene).profile(of: grown, by: resource).fact
    }

    #expect(fact(by: .memory) == "grew from 3 GB to 16 GB in 5h 0m")
    #expect(fact(by: .cpu) == "docker-compose, docker and 2 more")
  }

  @Test func `a Session that rests says for how long, from an hour on`() throws {
    #expect(
      try Self.profile(.session(.idle, active: 66), of: 100).fact == "no activity for 2d 18h")
    #expect(
      try Self.profile(.session(.waiting, active: 1), of: 100).fact == "no activity for 1h 0m")
    #expect(try Self.profile(.session(.idle, active: 0.9), of: 100).fact == "1 process")
    #expect(try Self.profile(.session(.working, active: 66), of: 100).fact == "1 process")
  }

  @Test func `an engine says who runs in it`() throws {
    #expect(
      try Self.profile(ProposalOfEngineTests.service(.working, .idle)).fact
        == "2 Sessions run in it, 1 of them is working")
  }

  @Test func `a helper that rests says so, and what starts it again`() throws {
    let profile = try Self.profile(Scene(processes: [IdleHelperTests.gradle]))

    #expect(profile.text == "Idle for 3h 2m · the next build starts it again")
  }

  /// A dev server in the folder of a Project. That it is one is known from a Session that has worked
  /// there.
  static func server(_ pid: Int32 = 200) -> ProcessRecord {
    .make(
      pid, path: "/opt/bin/node", arguments: ["node", "node_modules/.bin/vite"],
      cwd: Scene.storefront)
  }

  @Test func `a server that rests says for how long`() throws {
    let scene = Scene.leftBehind(Self.server())

    #expect(try Self.profile(scene).text == "Project storefront · no work for 3h 2m")
  }

  @Test func `a group does not rest while one of its processes works`() throws {
    let scene = Scene.leftBehind(Self.server(200), Self.server(201)).with {
      $0.idle[201] = .busy(since: Scene.ago(minutes: 5))
    }

    #expect(scene.findings.flatMap(\.processes).map(\.pid) == [200])
    #expect(try Self.profile(scene).text == "Project storefront · 2 processes")
  }

  @Test func `a program of macOS that works says when that is normal`() throws {
    let scene = Self.busy(
      Scene(processes: [
        .make(
          200,
          path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/"
            + "Versions/A/Support/mds_stores", user: 0),
        .make(
          201,
          path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/"
            + "Versions/A/Support/mdworker_shared"),
      ]), [200: 100, 201: 31])

    #expect(
      try Self.profile(scene, by: .cpu).text
        == "Part of macOS · busy when many files are new or changed, for example after an update "
        + "of macOS")
    // How much memory it holds has nothing to do with that.
    #expect(try Self.profile(scene, by: .memory).fact == "2 processes")
  }

  @Test func `a virtual machine says which commands use it, at most two of them`() throws {
    // That it works without a break says less than who makes it work.
    let scene = Self.busy(ProcessProfileTests.commands(using: "Docker Desktop"), [200: 90])
      .with { $0.idle[200] = .busy(since: Scene.ago(hours: 3)) }
    let two = scene.with { $0.processes.removeAll { [310, 320].contains($0.pid) } }

    #expect(
      try Self.profile(scene, by: .cpu).fact
        == "docker-compose, docker and 2 more")
    #expect(
      try Self.profile(two, by: .memory).fact
        == "docker build in storefront, docker exec")
  }

  @Test func `commands that read the same are told once`() throws {
    let build = { ProcessProfileTests.docker($0, parent: 100, "docker", "build", ".", after: 900) }
    let scene = Scene.session(.working, BelongingTests.machine, build(300), build(301)).with {
      $0.inducedLoad = [
        BelongingTests.load(
          .virtualMachine(tool: "Docker Desktop"), of: "Docker Desktop", BelongingTests.machine)
      ]
    }

    #expect(try Self.profile(scene).fact == "docker build in storefront")
  }

  // MARK: Its processes

  @Test func `the processes come from the one that takes the most of the resource`() throws {
    let scene = Self.busy(
      .session(
        .working, Self.example(200, parent: 100, megabytes: 10),
        Self.example(201, parent: 100, megabytes: 30),
        Self.example(202, parent: 100, megabytes: 20)),
      [200: 9, 201: 1, 202: 9])
    let group = try Self.group(scene, of: 200)
    func processes(by resource: Resource) -> [ProcessProfile] {
      Self.profiler(of: scene).processes(of: group, by: resource)
    }

    #expect(processes(by: .memory).map(\.process.pid) == [201, 202, 200, 100])
    // Those that take the same do not change places from one look to the next.
    #expect(processes(by: .cpu).map(\.process.pid) == [200, 202, 201, 100])
    #expect(processes(by: .cpu).map { $0.amount(of: .cpu) } == [9, 9, 1, 0])
    #expect(processes(by: .memory)[0].amount(of: .memory) == 30 * 1_048_576)
  }

  // MARK: How much of it is slow

  /// The Session with the tests while a person has slowed these down.
  static func slow(_ pids: Int32...) -> Scene {
    tests.with { $0.slowed = Set(pids.map { example($0).key }) }
  }

  @Test func `a group says how much of it is slow, and only that`() throws {
    #expect(try Self.profile(Self.tests).slowness == nil)
    #expect(try Self.profile(Self.slow(9)).slowness == nil)
    #expect(try Self.profile(Self.slow(201, 9)).slowness == .part(1, of: 4))
    #expect(try Self.profile(Self.slow(200, 201, 202)).slowness == .part(3, of: 4))
    #expect(try Self.profile(Self.slow(100, 200, 201, 202)).slowness == .whole)
  }

  @Test func `what has ended is neither slow nor one of those that are not`() throws {
    let ended = { (scene: inout Scene) in
      scene.processes.append(.make(203, parent: 200, path: "/opt/bin/vitest", zombie: true))
    }

    #expect(try Self.profile(Self.slow(200, 201).with(ended)).slowness == .part(2, of: 4))
    #expect(
      try Self.profile(Self.slow(100, 200, 201, 202).with(ended)).slowness == .whole)
    #expect(try Self.profile(Self.slow(203).with(ended)).slowness == nil)
  }

  /// A row is drawn again when what it gets has changed. The processes of a busy group are other
  /// ones with every look, and what is said about it is not.
  @Test func `a group is the same for as long as nothing else is said about it`() throws {
    let looks = [[200: 40.0, 201: 60.0], [200: 44.0, 201: 58.0], [200: 80.0, 202: 9.0]].map {
      Self.busy(Self.tests, $0)
    }
    let profiles = try looks.map { try Self.profile($0, by: .cpu) }

    #expect(profiles[0] == profiles[1])
    #expect(profiles[0].fact == "4 processes, most of it vitest")
    #expect(try Self.profile(Self.busy(Self.tests, [202: 90]), by: .cpu) != profiles[0])
  }

  // MARK: Its Verdict

  @Test func `the Verdict has the reason of the process it comes from`() throws {
    let shared = Scene(processes: [Self.example(200), Self.example(201, user: 0)])
    let session = Scene.session(.idle, active: 2, Self.example(200, parent: 100, user: 0))

    // The other one need not stay, so this one is named.
    #expect(
      try Self.profile(shared).verdict
        == Verdict(.leaveIt, "example of another user has to stay."))
    #expect(try Self.profile(session).verdict == session.verdict(of: 100))
  }

  @Test func `a Session nothing runs for says why it has its Verdict`() throws {
    func verdict(_ state: SessionState) -> Verdict? {
      let service = ProcessRecord.make(200, path: "/opt/bin/opencode")
      let session = Session.make(
        "b", root: service, harness: .openCode, state: state, ownsRoot: false, engines: [service])
      let scene = Scene(
        processes: [service], sessions: [session],
        engines: [Engine(root: service.key, harness: .openCode, comesBack: true)])
      return Self.profiler(of: scene).profile(
        of: LoadGroup(
          id: "session:\(session.id)", title: "x", kind: .session(session.id), project: nil,
          cpuPercent: 0, memoryBytes: 0, processes: [], isWindowless: true), by: .cpu
      ).verdict
    }

    #expect(verdict(.working) == Verdict(.inUse, "It is working right now."))
    #expect(verdict(.idle) == Verdict(.yourCall, "Nothing of its own runs."))
  }
}
