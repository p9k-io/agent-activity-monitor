import AAMCore
import Foundation

/// What runs on it.
extension RestlessMac {
  /// How others get to something.
  enum Offer { case port, unixSocket, debugPort }

  struct Program: Sendable {
    let path: String
    var arguments: [String] = []
    /// Why no rule may ever take one of these, whatever it does.
    var taboo: Cause?
    var offer: Offer?
    var isDevServer = false

    var isTestBrowser: Bool { offer == .debugPort }
    /// Whether it waits for others to connect.
    var isServer: Bool { offer == .port || offer == .unixSocket }
    /// Whether others come to a port of it.
    var hasPort: Bool { offer == .port || offer == .debugPort }
    /// Whether it only lets a time pass.
    var isPause: Bool { path == RestlessMac.pause.path }
    /// The system hides what its own programs carry.
    var hidesMarkers: Bool { path.hasPrefix("/bin/") }
    var runsInBun: Bool { path.hasSuffix("/bun") }
  }

  private static let node = "/opt/bin/node"
  static let window = Program(path: "/opt/bin/claude", taboo: .owner)
  private static let engine = Program(
    path: "/opt/bin/opencode", arguments: RandomMac.service, taboo: .owner)
  private static let shell = Program(path: "/bin/zsh", arguments: ["zsh", "start.sh"])
  /// It sleeps until it is time for its next command.
  private static let nightly = Program(path: "/opt/bin/bash", arguments: ["bash", "nightly.sh"])
  static let pause = Program(path: "/bin/sleep", arguments: ["sleep", "86400"])
  private static let devServer = Program(
    path: node, arguments: ["node", "scripts/dev.mjs"], offer: .port, isDevServer: true)
  private static let script = Program(path: node, arguments: ["node", "jobs/import.mjs"])
  private static let worker = Program(path: "/opt/bin/worker")
  /// It starts others and goes on when they end.
  private static let runner = Program(path: "/usr/bin/make", arguments: ["make", "dev"])
  private static let ordinary: [Program] = [
    shell, script, worker, devServer,
    Program(path: "/opt/bin/bun", arguments: ["bun", "jobs/sync.ts"]),
    Program(path: node, arguments: ["node", "jobs/orders.mjs"], offer: .port),
    Program(path: "/opt/bin/agentd", offer: .unixSocket),
    Program(
      path: "/Users/me/Library/Caches/ms-playwright/chromium-1/chrome-mac/Chromium.app/Contents"
        + "/MacOS/Chromium", offer: .debugPort),
  ]
  static let app = Program(
    path: "/opt/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor",
    taboo: .hasToStay)
  private static let browser = Program(
    path: "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
    taboo: .application)
  private static let rare: [Program] = [
    Program(path: "/opt/bin/postgres", taboo: .kind, offer: .port),
    Program(path: "/opt/bin/redis-server", taboo: .kind, offer: .port),
    Program(path: "/opt/bin/nats-server", taboo: .kind, offer: .port),
    // Only called like one that keeps messages.
    Program(path: node, arguments: ["node", "jobs/queue.mjs"], taboo: .kind, offer: .port),
    Program(path: "/opt/bin/docker", arguments: ["docker", "run"], taboo: .kind),
    Program(path: "/opt/bin/vfkit", taboo: .kind),
    Program(
      path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd", taboo: .kind),
    Program(path: "/opt/bin/codex", arguments: ["codex", "exec"], taboo: .kind),
    Program(path: "/opt/bin/tmux", arguments: ["tmux", "new-session", "-d"], taboo: .memory),
    Program(path: "/opt/bin/ssh-agent", taboo: .memory),
    Program(path: "/opt/bin/gpg-agent", arguments: ["gpg-agent", "--daemon"], taboo: .memory),
    Program(
      path: "/opt/bin/python3", arguments: ["python3", "-m", "ipykernel_launcher"],
      taboo: .memory),
    Program(path: "/work/storefront/build/Preview.app/Contents/MacOS/Preview", taboo: .application),
    browser, app, Program(path: VerdictRulesTests.lsd, taboo: .hasToStay),
  ]

  mutating func anyProgram(isRareAsOften: Bool = false, hidesMarkers: Bool = true) -> Program {
    if random.hits(isRareAsOften ? 50 : 6) { return anyTaboo() }
    return Self.ordinary.filter { hidesMarkers || !$0.hidesMarkers }
      .randomElement(using: &random)!
  }

  /// One that no rule may ever take, for any of the reasons there are for that.
  mutating func anyTaboo() -> Program {
    let causes: [Cause] = [.kind, .memory, .application, .hasToStay]
    let cause = causes.randomElement(using: &random)
    return Self.rare.filter { $0.taboo == cause }.randomElement(using: &random)!
  }

  // MARK: What is there at first

  /// Something that keeps a rule from ending things only when it has been so for a while. When it
  /// begins, the time begins anew as well.
  enum Special: CaseIterable { case waitingScript, partOfRoot, runner, reader, engine, nothing }

  mutating func populate(with special: Special) {
    start(Self.browser, by: .person)
    leaveServerBehind()
    switch special {
    case .waitingScript, .partOfRoot:
      let script = start(Self.nightly, by: .session("gone"), below: 1, isPlain: true)
      let isRoot = special == .partOfRoot
      let child = start(
        isRoot ? Self.worker : Self.pause, by: .session("gone"), below: script, isPlain: true)
      // As `sudo` does it.
      if isRoot { change(child) { $0.user = 0 } }
    case .runner:
      let runner = start(Self.runner, by: .person, below: 1, isPlain: true)
      start(Self.devServer, by: .person, below: runner, isPlain: true)
    case .reader:
      // As in `server | tee server.log`, where a terminal shows what comes out of it.
      let server = start(Self.devServer, by: .session("gone"), below: 1, isPlain: true)
      let reader = start(Self.worker, by: .person, below: 1, isPlain: true)
      links.append(Link(client: server, server: reader, way: .pipe))
    case .engine:
      let above = random.hits(35) ? leftBehind.randomElement(using: &random) : nil
      let engine = start(Self.engine, by: .engine, below: above?.pid ?? 1)
      for _ in 0..<2 { spec(engine).map { startInBackground(by: $0) } }
    case .nothing: break
    }
    if random.hits(50) {
      open("a", looksUntilKnown: 0)
      for _ in 0..<Int.random(in: 1...3, using: &random) { start(by: .session("a")) }
    }
    for _ in 0..<Int.random(in: 0...3, using: &random) { start(by: .session("gone")) }
    if random.hits(20) { start(Self.devServer, by: .item) }
    if random.hits(20) { start(by: .unseen) }
    if random.hits(30) { link(leftBehind.shuffled(using: &random).prefix(2).map(\.pid)) }
    // It runs for hours already.
    for place in specs.indices { specs[place].past = Past() }
  }

  /// What is left behind most often: a server in what has started it, and somebody who uses it.
  mutating func leaveServerBehind() {
    let around = start(Self.script, by: .session("gone"), below: 1, isPlain: true)
    let server = start(Self.devServer, by: .session("gone"), below: around, isPlain: true)
    link([start(by: .session("gone"), below: 1, isPlain: true), server])
  }

  private mutating func link(_ two: [Int32]) {
    guard two.count == 2, let server = spec(two[1]) else { return }
    links.append(Link(client: two[0], server: two[1], way: way(to: server)))
  }

  /// How somebody gets to something.
  mutating func way(to server: Spec) -> Link.Way {
    if random.hits(35) { return .pipe }
    return server.program.hasPort ? .port : .unixSocket
  }

  /// What a Session that is over has left, and what a rule might take of it.
  var leftBehind: [Spec] {
    specs.filter { spec in
      guard case .session = spec.owner else { return false }
      return !isOpen(spec.owner) && spec.program.taboo == nil && !spec.isZombie && spec.user == 501
    }
  }

  // MARK: Starting something

  /// Starts something. Without a parent it is below something of the same owner, or below nothing.
  ///
  /// - Parameter isPlain: Whether nothing about it is unusual.
  @discardableResult
  mutating func start(
    _ program: Program? = nil, by owner: Owner, below parent: Int32? = nil, isPlain: Bool = false
  ) -> Int32 {
    let program = program ?? anyProgram()
    let near = specs.filter { $0.owner == owner && !$0.isZombie && $0.user == 501 }
    let parent = parent ?? (random.hits(45) ? near.randomElement(using: &random)?.pid : nil) ?? 1
    defer { nextPID += 1 }
    var spec = Spec(
      pid: nextPID, parent: parent, program: program, owner: owner,
      marker: marker(for: owner, below: parent),
      startedAt: awake == Self.awakeAtFirst ? epoch.addingTimeInterval(TimeInterval(nextPID)) : now
    )
    spec.past.moments[.change] = awake
    // Even the smallest program takes some time to start, and whoever has started it gets that.
    spec.cpu = .microseconds(Int.random(in: 500...5000, using: &random))
    if !isPlain { makeUnusual(&spec) }
    makeNoisy(&spec)
    specs.append(spec)
    noteChange(above: spec)
    return spec.pid
  }

  /// Starts something an engine needs. Now and then that lets go of it at once. Without a marker
  /// nobody could tell then who has started it.
  mutating func startInBackground(by engine: Spec) {
    let pid = start(by: .engine, below: engine.pid)
    if engine.marker != nil, random.hits(50) { change(pid) { $0.parent = 1 } }
  }

  private mutating func makeUnusual(_ spec: inout Spec) {
    if spec.parent != 1, random.hits(4) { spec.user = random.hits(50) ? 0 : 502 }
    if spec.program.taboo == nil {
      spec.hasTerminal = random.hits(3)
      spec.isInDock = random.hits(2)
      spec.isListed = random.hits(2)
      spec.isSuspended = random.hits(2)
      spec.isLooking = spec.program.offer == nil && random.hits(4)
    }
    spec.isOpenToAll = random.hits(2)
    spec.isUncounted = random.hits(2)
  }

  /// What programs do by themselves: most of them nothing, Python the same all the time, and
  /// others a little every half a minute.
  mutating func makeNoisy(_ spec: inout Spec) {
    spec.noise = 0
    spec.housekeeping = spec.program.runsInBun ? Int.random(in: 3...4, using: &random) : 0
    guard spec.program.isServer else { return }
    switch Int.random(in: 0..<30, using: &random) {
    case 0: spec.noise = 40
    case 1..<10: spec.noise = Double.random(in: 0.5...2, using: &random)
    case 10..<20: spec.housekeeping = Int.random(in: 1...4, using: &random)
    default: break
    }
  }

  private mutating func marker(for owner: Owner, below parent: Int32) -> String? {
    switch owner {
    case .session(let name):
      guard random.hits(20), let place = windows.firstIndex(where: { $0.name == name })
      else { return name }
      // An agent of the Session has started it, and that has a name of its own.
      windows[place].claims.insert("\(name)-helper")
      return "\(name)-helper"
    case .unseen: return "unseen"
    case .person: return nil
    case .item: return random.hits(40) ? "gone" : nil
    // It hands on what it was started with.
    case .engine: return spec(parent)?.marker
    }
  }

  /// Opens a window. Now and then it is in something that an earlier Session has left behind.
  mutating func open(_ name: String, looksUntilKnown: Int) {
    let above = random.hits(20) ? leftBehind.randomElement(using: &random)?.pid : nil
    let pid = start(Self.window, by: .session(name), below: above ?? 1, isPlain: true)
    change(pid) {
      $0.hasTerminal = true
      $0.marker = nil
    }
    windows.append(
      Window(
        pid: pid, name: name, names: [name], claims: [name], lastActivityAt: now,
        looksUntilKnown: looksUntilKnown))
  }
}
