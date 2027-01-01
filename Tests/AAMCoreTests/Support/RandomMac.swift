import AAMCore
import Foundation

/// Random numbers that are the same in every run.
struct FixedRandom: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }

  /// True in so many of a hundred cases.
  mutating func hits(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &self) < percent }
}

/// A Mac nobody would set up by hand: whatever can hang below something does so somewhere.
///
/// It knows what each process is because it has made it that way, so a test need not ask the code
/// it is about.
struct RandomMac {
  /// One process, in a form that can be changed.
  struct Spec {
    let pid: Int32
    var parent: Int32
    var group: Int32
    var path: String
    var arguments: [String] = []
    var user: UInt32 = 501
    var started: TimeInterval = 0
    var isZombie = false
    var isInDock = false
    var ignoresRequest = false
    var markers: [String: String] = [:]

    var record: ProcessRecord {
      .make(
        pid, parent: parent, group: group, path: path, arguments: arguments,
        cwd: VerdictScene.storefront, user: user, startedAfter: started, zombie: isZombie,
        terminal: path == "/bin/zsh", markers: markers, ignoresPoliteRequest: ignoresRequest,
        inDock: isInDock)
    }

    var key: ProcessRecord.Key {
      .init(pid: pid, startedAt: epoch.addingTimeInterval(started))
    }
    /// Whether a person takes it for an application. None here starts from itself.
    var isApplication: Bool { isInDock || path.hasPrefix("/Applications/") }
    /// No look finds one that has ended.
    var isEngine: Bool { arguments == RandomMac.service && !isZombie }
    /// Whether it is the engine all windows of OpenCode share, and not one that a person has started
    /// for something of theirs.
    var isShared: Bool { isEngine && pid % 2 == 0 }
    var isOpenCode: Bool { path == "/opt/bin/opencode" }
    var isWindow: Bool { RandomMac.harnesses.contains(path) && arguments.isEmpty }
    /// Whether it is a server that a window of OpenCode may have for itself.
    var isOwnServer: Bool { arguments == RandomMac.ownServer }
    /// Whether it is the machine the system has started for Docker Desktop.
    var isDockers: Bool { path == RandomMac.machine }
    var isDocker: Bool { path == RandomMac.docker }
    /// Whether everything in a virtual machine stops when it ends.
    var stopsMachine: Bool {
      ["/opt/bin/vfkit", "/opt/bin/limactl", "/opt/bin/tart"].contains(path) || isDockers
    }
    /// Whether the machine that stops then is there for containers.
    var stopsContainers: Bool { path == "/opt/bin/limactl" || isDockers }
    /// Whether nothing but macOS tells that a virtual machine may run in it.
    var mayRunMachine: Bool { path == RandomMac.sandbox || isDocker }
    /// Whether macOS needs it.
    var isNeeded: Bool { path == VerdictRulesTests.lsd || path == VerdictRulesTests.loginwindow }
    /// Whether it only hands on what it reads, so that it has nothing to do once nobody writes.
    var isFilter: Bool { path == RandomMac.tee }
    /// Whether it is a program of a Harness, which reads what its tools print.
    var isHarness: Bool { RandomMac.harnesses.contains(path) }
    /// Whether it takes what it reads from a pipe for its input.
    var readsInput: Bool { pid % 3 == 0 }
    var isDevServer: Bool { arguments == ["node", "/opt/bin/vite"] }
    /// Whether it has started since launchd was asked what it runs.
    var isNew: Bool { key.startedAt > VerdictScene.now }
    /// Whether it starts again whatever it has started.
    var isManager: Bool { arguments == VerdictRulesTests.pm2.arguments || isSupervisord }
    /// Whether nothing tells who has added what it runs.
    var isSupervisord: Bool { arguments == VerdictRulesTests.supervisord.arguments }
    /// Whether it only hands on what it was told to run.
    var isShell: Bool { path == "/bin/zsh" }
    /// Whether everything in it is on a terminal that somebody may look at.
    var isTerminalServer: Bool { path == RandomMac.tmux }
  }

  static let service = ["opencode", "serve", "--service"]
  static let ownServer = ["opencode", "serve", "--stdio"]
  fileprivate static let sandbox = "/opt/bin/sandbox"
  fileprivate static let tee = "/usr/bin/tee"
  fileprivate static let tmux = "/opt/bin/tmux"
  private static let app = "/Applications/Example.app/Contents/MacOS/Example"
  fileprivate static let docker = "/Applications/Docker.app/Contents/MacOS/Docker Desktop"
  fileprivate static let machine = BelongingTests.machine.executablePath
  static let harnesses = ["/opt/bin/claude", "/opt/bin/codex", "/opt/bin/opencode"]
  /// The first ones run most often, and so does what is in here more than once.
  private static let programs: [(path: String, arguments: [String])] = [
    ("/bin/zsh", []), ("/opt/bin/worker", []), ("/opt/bin/node", ["node", "jobs/import.mjs"]),
    ("/opt/bin/node", ["node", "/opt/bin/vite"]), ("/opt/bin/claude", []),
    ("/opt/bin/opencode", []), ("/opt/bin/opencode", service), ("/opt/bin/codex", []),
    (app, []), (app, []), ("/opt/bin/opencode", ownServer), (tee, ["tee", "dev.log"]),
    ("/opt/bin/node", VerdictRulesTests.pm2.arguments), (tmux, ["tmux", "new-session", "-d"]),
    (VerdictRulesTests.supervisord.executablePath, VerdictRulesTests.supervisord.arguments),
    ("/opt/bin/files-mcp", []), ("/opt/bin/gopls", []), ("/opt/bin/docker", ["docker", "run"]),
    ("/opt/bin/vfkit", []), ("/opt/bin/limactl", ["limactl", "hostagent"]),
    ("/opt/bin/tart", ["tart", "run"]), (sandbox, []), (sandbox, []), (docker, []), (docker, []),
    (docker, []), (machine, []), (machine, []), ("/usr/libexec/exampled", []),
    (VerdictRulesTests.lsd, []), (VerdictRulesTests.loginwindow, []),
  ]

  private(set) var random: FixedRandom
  var specs: [Spec] = []
  var sessions: [Session] = []
  var protected: Set<Int32> = []
  private var idle: [Int32: IdleTime] = [:]
  /// Who has connected to whom. Nil when macOS does not say.
  private(set) var connections: [(client: Int32, server: Int32)]? = []
  /// Each from whoever writes into it to whoever reads from it.
  private(set) var pipes: [(from: Int32, to: Int32)] = []
  /// Whether macOS says who keeps the Mac awake, and who may run virtual machines.
  private(set) var tellsAwake = true
  private(set) var tellsMachines = true
  private(set) var kept: [Kept] = []
  private(set) var requests: [CleanupRequest] = []
  /// What a dialog is about. Most of what changes later happens there.
  var focus: Set<Int32> = []
  private var nextPID: Int32 = 100

  init(seed: UInt64) {
    random = FixedRandom(seed: seed)
    for _ in 0..<Int.random(in: 4...26, using: &random) { start() }
    for spec in specs where spec.isWindow && random.hits(70) { open(spec) }
    for spec in specs where spec.isEngine && random.hits(40) { runWindowless(in: spec) }
    for _ in 0..<Int.random(in: 0...6, using: &random) { change(.activity) }
    for _ in 0..<Int.random(in: 0...3, using: &random) { pipe() }
    if random.hits(15) { change(.protection) }
    tellsAwake = random.hits(85)
    tellsMachines = random.hits(85)
    requests = [
      CleanupRequest(
        id: "r1", createdAt: epoch, requester: sessions.randomElement(using: &random)?.id,
        reason: "", targets: pick(upTo: 4))
    ]
    // What a person keeps has seldom started anything, so on every fifth Mac it has.
    let last = specs.last { spec($0.parent) != nil }
    if seed.isMultiple(of: 5), let starter = last.flatMap({ spec($0.parent) }) { keep(starter) }
  }

  func spec(_ pid: Int32) -> Spec? { specs.first { $0.pid == pid } }

  private mutating func keep(_ spec: Spec) {
    kept.append(Kept(key: spec.key, name: spec.record.name, since: VerdictScene.now))
  }

  /// Whether a process is known to work right now. Nobody watches those of somebody else.
  func works(_ spec: Spec) -> Bool {
    if spec.user == 501, case .busy = idle[spec.pid] { true } else { false }
  }

  /// Whether nobody can tell what a process has done lately.
  func isUnwatched(_ spec: Spec) -> Bool {
    if spec.user == 501, case .notWatched? = idle[spec.pid] { true } else { spec.user != 501 }
  }

  /// The shells with an engine or the window of a Session somewhere below them.
  var shellsAboveOthers: [Spec] {
    let windows = Set(sessions.flatMap(\.openWindows))
    let others = specs.filter { $0.isEngine || windows.contains($0.key) }
    let above = Set(others.flatMap(starters).map(\.pid))
    return specs.filter { $0.isShell && !$0.isZombie && above.contains($0.pid) }
  }

  /// Who has started a process, who has started that one, and so on.
  private func starters(of spec: Spec) -> [Spec] {
    sequence(state: spec.parent) { next in
      let above = self.spec(next)
      next = above?.parent ?? 0
      return above
    }.map(\.self)
  }

  // MARK: Making it

  private mutating func start(after seconds: TimeInterval = 0) {
    let pid = nextPID
    nextPID += 1
    let half = Self.programs.count / 2
    let program = Self.programs.prefix(random.hits(60) ? half : Self.programs.count)
      .randomElement(using: &random)!
    // Deep trees are where things go wrong, so what came last gets children most often. What has
    // ended has none.
    let living = specs.filter { !$0.isZombie }
    let near = living.filter { focus.contains($0.pid) }.randomElement(using: &random)
    let nearest =
      random.hits(60) ? near ?? living.last : living.randomElement(using: &random)
    // An application that another part of it has started is not the application.
    let above = random.hits(75) && program.path != Self.docker ? nearest : nil
    let isSameGroup = random.hits(50)
    var spec = Spec(
      pid: pid, parent: above?.pid ?? 1, group: isSameGroup ? above?.group ?? pid : pid,
      path: program.path == Self.app
        ? "/Applications/App\(pid).app/Contents/MacOS/App\(pid)" : program.path,
      arguments: program.arguments, started: seconds)
    if random.hits(8) { spec.user = random.hits(50) ? 0 : 502 }
    spec.isZombie = random.hits(4)
    spec.isInDock = random.hits(3) && !spec.isDockers
    spec.ignoresRequest = random.hits(10)
    if random.hits(25) { spec.markers = ["ID": random.hits(50) ? "gone" : "\(100 + pid % 20)"] }
    specs.append(spec)
  }

  private mutating func open(_ window: Spec) {
    guard !isOpen(window) else { return }
    let isOpenCode = window.isOpenCode
    let engines = specs.filter { $0.isEngine && isOpenCode && random.hits(60) }
    let second = specs.last {
      $0.isWindow && $0.path == window.path && $0.pid > window.pid && !isOpen($0)
    }
    let branches = specs.filter { spec in
      !spec.isEngine && engines.contains { $0.pid == spec.parent } && random.hits(50)
    }
    let state = SessionState.allCases.randomElement(using: &random)!
    sessions.append(
      .make(
        "\(window.pid)", root: window.record,
        harness: isOpenCode ? .openCode : window.path == "/opt/bin/codex" ? .codex : .claudeCode,
        project: VerdictScene.storefront, title: "Task \(window.pid)", state: state,
        lastActivity: VerdictScene.ago(hours: [0, 2, 30].randomElement(using: &random)!),
        resume: "resume \(window.pid)", markers: ["ID": ["\(window.pid)"]],
        otherWindows: random.hits(40) ? [second?.record].compactMap(\.self) : [],
        branches: branches.map(\.record), engines: engines.map(\.record)))
  }

  private func isOpen(_ window: Spec) -> Bool {
    sessions.contains { $0.openWindows.contains(window.key) }
  }

  private mutating func runWindowless(in engine: Spec) {
    let taken = Set(sessions.flatMap(\.branches))
    let branches = specs.filter {
      !$0.isEngine && $0.parent == engine.pid && !taken.contains($0.key) && random.hits(50)
    }
    sessions.append(
      .make(
        "w\(engine.pid)", root: engine.record, harness: .openCode, project: VerdictScene.storefront,
        title: "Task in \(engine.pid)", state: random.hits(50) ? .working : .idle,
        lastActivity: VerdictScene.now, ownsRoot: false, branches: branches.map(\.record),
        engines: [engine.record]))
  }

  /// What one process writes another one reads, and so does what that has started. A filter hands
  /// it on to the next one.
  private mutating func pipe() {
    let living = specs.filter { !$0.isZombie }
    let filters = living.filter(\.isFilter)
    guard var writer = living.randomElement(using: &random) else { return }
    repeat {
      let isFiltered = random.hits(50) && !filters.isEmpty
      let reader = (isFiltered ? filters : living).randomElement(using: &random)!
      pipes.append((writer.pid, reader.pid))
      for child in living where child.parent == reader.pid && random.hits(30) {
        pipes.append((writer.pid, child.pid))
      }
      writer = reader
    } while writer.isFilter && random.hits(75)
  }

  private mutating func pick(upTo count: Int) -> [ProcessRecord.Key] {
    (0..<Int.random(in: 1...count, using: &random)).compactMap { _ in
      specs.randomElement(using: &random)?.key
    }
  }

  // MARK: What changes while a dialog is open

  enum Change: CaseIterable {
    case start, end, reuse, activity, open, state, dock, user, protection, engine
  }

  mutating func change(_ change: Change) {
    let near = specs.indices.filter { focus.contains(specs[$0].pid) }
    guard
      let index = (random.hits(60) ? near.randomElement(using: &random) : nil)
        ?? specs.indices.randomElement(using: &random)
    else { return }
    let spec = specs[index]
    switch change {
    case .start: start(after: VerdictScene.now.timeIntervalSince(epoch) + 1)
    case .end: end(spec)
    case .reuse:
      // The system gives the number to somebody else.
      end(spec)
      var other = Spec(pid: spec.pid, parent: 1, group: spec.pid, path: "/opt/bin/worker")
      other.started = 60
      specs.append(other)
    case .activity:
      idle[spec.pid] = [
        .busy(since: VerdictScene.ago(minutes: 1)), .notWatched,
        .idle(since: VerdictScene.ago(minutes: 5), exactly: true),
      ].randomElement(using: &random)!
      if random.hits(30), let client = specs.randomElement(using: &random) {
        connections = random.hits(10) ? nil : [(client.pid, spec.pid)]
      }
      if random.hits(10) { keep(spec) }
    case .open: if spec.isWindow { open(spec) }
    case .state:
      guard let place = sessions.indices.randomElement(using: &random) else { return }
      sessions[place] = sessions[place].with(
        state: SessionState.allCases.randomElement(using: &random)!)
    case .dock: if !spec.isDockers { specs[index].isInDock.toggle() }
    case .user: specs[index].user = 0
    case .protection:
      // The app runs in it. Nothing runs in what has ended.
      protected = Set(([spec] + starters(of: spec)).filter { !$0.isZombie }.map(\.pid))
    case .engine:
      // A shell becomes the last program it runs.
      guard spec.path == "/bin/zsh" else { return }
      specs[index].path = "/opt/bin/opencode"
      specs[index].arguments = Self.service
      sessions = sessions.map { $0.with(branches: $0.branches.filter { $0 != spec.key }) }
    }
  }

  /// Something starts or ends more often than anything else happens.
  mutating func changeSomething() {
    let changes = Change.allCases + [.start, .start, .start, .end, .end]
    change(changes.randomElement(using: &random)!)
  }

  /// What a process has started goes on, and launchd is its parent then.
  mutating func end(_ spec: Spec) {
    specs.removeAll { $0.pid == spec.pid }
    for index in specs.indices where specs[index].parent == spec.pid { specs[index].parent = 1 }
    sessions = sessions.filter { $0.root != spec.key }.map { session in
      session.with(otherWindows: session.otherWindows.filter { $0 != spec.key })
    }
  }

  // MARK: What a look finds

  /// The machine that works for a tool although it was not started by it.
  var machineOfTool: (machine: Spec, tool: Spec)? {
    guard let machine = specs.first(where: { $0.path == "/opt/bin/vfkit" }),
      let tool = specs.last(where: { $0.path == "/opt/bin/limactl" }),
      !starters(of: tool).contains(where: { $0.pid == machine.pid })
    else { return nil }
    return (machine, tool)
  }

  var machines: [Spec] { specs.filter { $0.isDockers || $0.path == "/opt/bin/vfkit" } }

  /// Whether nobody can see what a process holds open, because it runs for somebody else.
  func isHidden(_ pid: Int32) -> Bool { spec(pid).map { $0.user != 501 } ?? false }

  private var sockets: SocketTable? {
    connections.map { pairs in
      let connected = SocketTable.connecting(pairs)
      let piped = SocketTable.piping(
        pipes, asInputOf: Set(specs.filter(\.readsInput).map(\.pid)))
      return SocketTable(
        listeners: connected.listeners, connections: connected.connections,
        pipes: piped.pipes.filter { !isHidden($0.pid) })
    }
  }

  var scene: VerdictScene {
    VerdictScene(
      processes: specs.map(\.record), sessions: sessions,
      engines: specs.filter(\.isEngine).map {
        Engine(root: $0.key, harness: .openCode, comesBack: $0.isShared)
      }, idle: idle,
      parents: machineOfTool.map { [$0.machine.pid: $0.tool.pid] } ?? [:],
      inducedLoad: machines.filter(\.isDockers).map {
        BelongingTests.load(
          .virtualMachine(tool: "Docker Desktop"), of: "Docker Desktop", $0.record)
      }, sockets: sockets, keepAwake: tellsAwake ? [] : nil,
      mayRunMachines: tellsMachines ? Set(specs.filter(\.mayRunMachine).map(\.pid)) : nil,
      kept: kept,
      protected: protected, requests: requests
    ).with { $0.remember("gone", endedAt: VerdictScene.ago(hours: 5)) }
  }

  /// Something a person may want to end on this Mac. A look puts neither its groups nor its
  /// findings in an order that is the same in every run, so they get one here. It does not go by
  /// what something is called, or a better name would change what is drawn.
  mutating func subject(in look: VerdictScene.Look) -> CleanupSubject? {
    switch Int.random(in: 0..<7, using: &random) {
    case 0: return sessions.randomElement(using: &random).map { .session($0.id) }
    case 1, 2:
      return specs.randomElement(using: &random).map {
        .process($0.key, withWhatItStarted: random.hits(75))
      }
    case 3: return .processes(pick(upTo: 4))
    case 4:
      return look.groups.map(\.id).sorted().randomElement(using: &random).map { .group($0) }
    case 5: return .request("r1")
    default:
      var references = look.findings.sorted {
        ($0.processes.map(\.pid).min() ?? 0, $0.kind.rawValue)
          < ($1.processes.map(\.pid).min() ?? 0, $1.kind.rawValue)
      }.map(FindingReference.init)
      if random.hits(20) {
        // One of which nobody can say where it came from.
        references.append(
          FindingReference(
            kind: .ownerlessLeftover, title: "made up", processes: Set(pick(upTo: 5))))
      }
      return .findings(references.filter { _ in random.hits(60) })
    }
  }
}

extension Session {
  /// Where a person sees it.
  var openWindows: [ProcessRecord.Key] { (ownsRoot ? [root] : []) + otherWindows }

  /// The same Session doing something else.
  fileprivate func with(
    state: SessionState? = nil, otherWindows: [ProcessRecord.Key]? = nil,
    branches: [ProcessRecord.Key]? = nil
  ) -> Session {
    Session(
      id: id, root: root, project: project, workingDirectory: workingDirectory, title: title,
      state: state ?? self.state, lastActivityAt: lastActivityAt, resumeCommand: resumeCommand,
      markers: markers, ownsRoot: ownsRoot, otherWindows: otherWindows ?? self.otherWindows,
      branches: branches ?? self.branches, engines: engines)
  }
}
