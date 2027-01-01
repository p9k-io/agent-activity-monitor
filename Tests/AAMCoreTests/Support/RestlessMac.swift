import AAMCore
import Foundation

/// A Mac on which something goes on now and then while Cleanup rules watch it.
///
/// It knows whose each process is and when what has happened to it, because it has made that
/// happen. So a test need not ask the code it is about. What a look finds goes the way it goes in
/// the app: it is measured, remembered, attributed and judged by the code that does so there.
///
/// It leaves out what no look can find: something of a Session that neither carries its marker nor
/// was ever seen below it, something of an engine that has no marker and hangs below nothing, a
/// test browser that is used without a trace, and whatever is over before the next look and has
/// cost nobody anything.
struct RestlessMac {
  /// Whose something is.
  enum Owner: Hashable {
    /// A Session the app has seen, by the name that is also its marker. It may be over.
    case session(String)
    /// A Session that came and went before anybody looked.
    case unseen
    /// Somebody who has closed the terminal since.
    case person
    /// launchd, which runs it in the background.
    case item
    case engine
  }

  /// Somebody a process was connected with. Nil stands for everybody outside this Mac.
  struct Contact: Hashable {
    let other: ProcessRecord.Key?
    let isPipe: Bool
  }

  /// What has happened to a process, by how long the Mac had been awake then.
  struct Past {
    /// When each of these was last so: when it has worked, and also when a look has last found it
    /// in a state in which nobody can say that it rests.
    var moments: [Cause: TimeInterval] = [:]
    /// When a look has last found that a connection was new, or was gone.
    var contacts: [Contact: TimeInterval] = [:]
  }

  struct Spec {
    let pid: Int32
    var parent: Int32
    var program: Program
    var owner: Owner
    /// What it was started with, whether anybody can read that or not.
    var marker: String?
    let startedAt: Date
    var user: UInt32 = 501
    var isZombie = false
    var isInDock = false
    /// Whether macOS lists it among the running applications. It does so with every test browser.
    var isListed = false
    var hasTerminal = false
    var isSuspended = false
    /// Whether it has a UDP port open.
    var isOpenToAll = false
    /// Whether nobody can tell how often it calls the system.
    var isUncounted = false
    var cpu = Duration.zero
    var collected = Duration.zero
    var calls = 0
    var disk: UInt64 = 0
    /// How often it calls the system in a second while it does nothing.
    var noise = 0.0
    /// How often it does so every half a minute on top of that.
    var housekeeping = 0
    /// Whether it looks once a minute for something that somebody may put there.
    var isLooking = false
    var past = Past()

    var key: ProcessRecord.Key { ProcessRecord.Key(pid: pid, startedAt: startedAt) }

    /// - Parameter awake: How long the Mac was awake by now.
    func record(at awake: TimeInterval) -> ProcessRecord {
      ProcessRecord(
        pid: pid, parentPID: parent, groupID: pid, userID: user, startedAt: startedAt,
        executablePath: program.path, arguments: program.arguments,
        workingDirectory: VerdictScene.storefront,
        cpuTime: cpu(at: awake),
        residentBytes: 0, isZombie: isZombie, hasTerminal: hasTerminal,
        markers: program.hidesMarkers ? [:] : marker.map { ["ID": $0] } ?? [:],
        collectedCPUTime: collected, disk: DiskBytes(read: disk, written: 0), isInDock: isInDock,
        isListedAsApplication: isInDock || isListed || program.isTestBrowser,
        isSuspended: isSuspended)
    }

    func cpu(at awake: TimeInterval) -> Duration {
      cpu + (program.isTestBrowser ? .microseconds(40 * Int(awake)) : .zero)
    }

    func calls(at awake: TimeInterval) -> Int {
      calls + Int(noise * awake) + housekeeping * Int(awake / 30)
    }

    /// Another program runs in it from now on. What it has used so far stays.
    mutating func goOn(as other: Spec, at awake: TimeInterval) {
      let (cpu, calls) = (cpu(at: awake), calls(at: awake))
      self = other
      self.cpu += cpu - self.cpu(at: awake)
      self.calls += calls - self.calls(at: awake)
    }
  }

  /// Two that are connected, or one with somebody outside this Mac.
  struct Link: Equatable {
    enum Way { case port, unixSocket, pipe }

    let client: Int32
    var server: Int32?
    var way = Way.unixSocket
    /// Whether nobody has done anything for it yet and no look has seen it.
    var isUnnoticed = false

    func joins(_ pid: Int32) -> Bool { client == pid || server == pid }
  }

  /// A window with a Session in it, as its Harness tells about it.
  struct Window {
    let pid: Int32
    /// What the Session is called now, and everything it was called so far.
    var name: String
    var names: Set<String>
    /// The markers it says are its own.
    var claims: Set<String>
    var state = SessionState.idle
    var lastActivityAt: Date
    /// In how many looks its record will be there. Until then nobody can tell which Session it is.
    var looksUntilKnown = 0
  }

  /// What nobody can find out for some looks.
  enum Blindness: CaseIterable { case sockets, stillness, kept, notifications, oneProcess }

  // MARK: What is on it

  var random: FixedRandom
  var specs: [Spec] = []
  var windows: [Window] = []
  var links: [Link] = []
  /// Who keeps the Mac awake.
  var keepAwake: Set<Int32> = []
  var kept: Set<ProcessRecord.Key> = []
  /// What was asked to exit before and did not.
  var asked: Set<ProcessRecord.Key> = []
  var blind: [Blindness: Int] = [:]
  /// Whose sockets cannot be read while that is so.
  var unreadable: Int32 = 0
  var rules: CleanupRules
  var thresholds: StaleThresholds
  /// Whether the app offers all of it to a person, so that a rule cannot rely on that.
  let offersAll: Bool
  /// How many of a hundred steps something happens in.
  let restlessness: Int
  /// What the rules watch, each finding with its processes.
  var found: [[ProcessRecord.Key]] = []
  /// What is about to end, or else whatever the rules watch. What happens there matters most.
  var focus: Set<Int32> = []
  /// How many of a hundred things happen there.
  var attention = 60
  /// Whether something is about to end.
  var isClose = false
  var nextPID: Int32 = 100

  /// The time of what happens right now, by the clock and by how long the Mac was awake.
  var now = VerdictScene.now
  var awake = Self.awakeAtFirst
  /// How long it was awake when somebody began to watch.
  static let awakeAtFirst: TimeInterval = 100_000
  /// How much time is judged at once by the look that counts what happens now.
  var window: TimeInterval = 0
  /// Since when nobody has missed anything: the start of the app, or the end of the last sleep.
  var watchedSince = Self.awakeAtFirst
  /// When a look has last found a rule to be off.
  var ruleOffAt: [CleanupRule: TimeInterval] = [:]

  // MARK: What the app knows

  private var memory = Memory.empty
  private var meter = UsageMeter(cores: 8)
  private var activityWatch = ActivityWatch()
  /// What each process is was worked out once, as the app does it. That saves half of the time.
  private var catalog = ProgramCatalog.standard
  private var launch = LaunchState(readAt: VerdictScene.now)
  private var last: Snapshot?
  /// Who was connected with whom when a look could last tell, and whether only by pipes.
  private var pairs: [Set<ProcessRecord.Key?>: Bool] = [:]
  private var cleanup = AutomaticCleanup()

  init(seed: UInt64) {
    random = FixedRandom(seed: seed)
    restlessness = Int.random(in: 0...10, using: &random)
    offersAll = seed.isMultiple(of: 2)
    rules = CleanupRules(
      enabled: Set(CleanupRule.allCases),
      leftoversAfter: .seconds(60 * Int.random(in: 3...8, using: &random)),
      devServersAfter: .seconds(60 * Int.random(in: 4...10, using: &random)))
    let waits = [2, 5, 15].map { Duration.seconds(60 * $0) }
    thresholds = StaleThresholds(
      idleSession: .seconds(random.hits(20) ? 1200 : 24 * 3600),
      idleDevServer: waits.randomElement(using: &random)!,
      orphan: waits.randomElement(using: &random)!,
      quietProject: waits.randomElement(using: &random)!)
    // It ended long ago.
    let end = VerdictScene.ago(hours: 5)
    memory.sessions[SessionID(harness: .claudeCode, value: "gone")] = Memory.PastSession(
      project: Project(root: VerdictScene.storefront), title: nil, markers: ["ID": ["gone"]],
      lastSeenAt: end, endedAt: end)
    let specials = Special.allCases
    populate(with: specials[Int(seed / 2) % specials.count])
    pairs = connected
    launch = LaunchState(readAt: now, person: .init(labelByPID: labels))
    // The app has been watching for hours, and nobody has done anything.
    memory.activityAsOf = now.addingTimeInterval(-1)
    memory.activityAwake = .seconds(awake - 1)
    for spec in specs where spec.user == 501 {
      memory.activity[spec.key] = Memory.Activity(
        lastBusyAt: VerdictScene.ago(hours: 3), isExact: true)
    }
  }

  func spec(_ pid: Int32) -> Spec? { specs.first { $0.pid == pid } }

  mutating func change(_ pid: Int32, _ change: (inout Spec) -> Void) {
    if let place = specs.firstIndex(where: { $0.pid == pid }) { change(&specs[place]) }
  }

  func children(of pid: Int32) -> [Spec] { specs.filter { $0.parent == pid } }

  /// Everything a process has started, and what that has started. An engine hangs below nobody.
  func below(_ pid: Int32) -> [Spec] {
    children(of: pid).filter { !isEngine($0) }.flatMap { [$0] + below($0.pid) }
  }

  /// Who has started a process, who has started that one, and so on.
  func above(_ spec: Spec) -> [Spec] {
    guard !isEngine(spec), let parent = self.spec(spec.parent) else { return [] }
    return [parent] + above(parent)
  }

  func isEngine(_ spec: Spec) -> Bool { spec.program.arguments == RandomMac.service }

  /// Whether a script waits for the time that this process lets pass.
  func isAwaited(_ spec: Spec) -> Bool {
    spec.program.isPause && self.spec(spec.parent) != nil
  }

  private var labels: [Int32: String] {
    Dictionary(
      specs.filter { $0.owner == .item && $0.parent == 1 }.map {
        ($0.pid, "com.example.\($0.pid)")
      },
      uniquingKeysWith: { first, _ in first })
  }

  func isOpen(_ owner: Owner) -> Bool {
    guard case .session(let name) = owner else { return false }
    return windows.contains { $0.names.contains(name) }
  }

  /// Whether something is of an open Session that has told by now which one it is.
  private func isKnown(_ owner: Owner) -> Bool {
    guard case .session(let name) = owner else { return false }
    return windows.contains { $0.names.contains(name) && $0.looksUntilKnown == 0 }
  }

  private var connected: [Set<ProcessRecord.Key?>: Bool] {
    Dictionary(
      links.map { link in
        ([spec(link.client)?.key, link.server.flatMap { spec($0) }?.key], link.way == .pipe)
      }, uniquingKeysWith: { $0 && $1 })
  }

  // MARK: What a look finds

  /// One look, with what the rules make of it.
  struct Look {
    let judgement: AutomaticCleanup.Judgement
    /// What the app offers a person.
    let offered: Set<ProcessRecord.Key>
  }

  mutating func look() -> Look {
    if last == nil { watchedSince = awake }
    let processes = specs.map { $0.record(at: awake) }
    catalog.learn(processes)
    let reading = Reading.of(
      processes, at: now, awake: .seconds(awake), sessions: sessions,
      engines: specs.filter(isEngine).map {
        Engine(root: $0.key, harness: .openCode, comesBack: false)
      }, memory: memory, unknownMarkers: unknownMarkers, catalog: catalog)
    remember(reading)
    noteWhatShows()

    let stale = StalenessRules(ownUser: 501, thresholds: thresholds, catalog: catalog)
    let candidates = stale.candidates(
      for: rules.enabled, in: reading, memory: memory, launch: launch, now: now)
    let sockets = blind[.sockets] == nil ? self.sockets : nil
    let known = blind[.kept] == nil ? kept : nil
    let planner = CleanupPlanner(ownUser: 501, protectingAppIn: reading.tree)
    let offered =
      if offersAll {
        Set(specs.map(\.key))
      } else {
        Set(
          ProcessProfiler(
            reading: reading, usage: Usage([:]), memory: memory,
            findings: stale.findings(in: reading, memory: memory, launch: launch, now: now),
            facts: MachineFacts(
              sockets: sockets, launch: launch, keepAwake: stillness?.keepAwake,
              mayRunMachines: sockets == nil ? nil : [],
              kept: (known ?? []).map { Kept(key: $0, name: "kept", since: now) }),
            planner: planner, now: now, catalog: catalog
          ).canGo.flatMap(\.processes))
      }
    let judgement = cleanup.judge(
      candidates.findings, offered: offered, thresholds: thresholds, rules: rules,
      reading: reading, memory: memory, sockets: sockets, stillness: stillness, kept: known,
      planner: planner, canNotify: blind[.notifications] == nil, now: now, catalog: catalog)
    // Whoever asks launchd has to wait for the answer, and it is there for the next look.
    if candidates.needsYoungerLaunchState, random.hits(70) || random.hits(3) {
      launch = LaunchState(readAt: now, person: .init(labelByPID: labels))
    }
    return Look(judgement: judgement, offered: offered)
  }

  /// What the app does with every look, whether a rule is on or not.
  private mutating func remember(_ reading: Reading) {
    let snapshot = reading.snapshot
    let usage = meter.measure(snapshot) ?? Usage([:])
    memory.absorb(reading)
    memory.watch(snapshot, after: last?.takenAt, ownUser: 501)
    if let last, let window = activityWatch.add(usage, from: last, to: snapshot) {
      memory.absorb(window, in: snapshot, ownUser: 501)
    }
    last = snapshot
  }

  /// Notes what shows only for as long as it lasts, and only when this look can tell.
  private mutating func noteWhatShows() {
    for rule in CleanupRule.allCases where !rules.enabled.contains(rule) {
      ruleOffAt[rule] = awake
    }
    if blind.isEmpty {
      for place in links.indices { links[place].isUnnoticed = false }
    }
    let canTellSockets = blind[.sockets] == nil
    for place in specs.indices {
      let spec = specs[place]
      let states: [(Cause, Bool)] = [
        (.owner, spec.owner == .engine || isKnown(spec.owner)), (.suspended, spec.isSuspended),
        (.waits, isAwaited(spec)), (.openPort, canTellSockets && spec.isOpenToAll),
        (.keepsAwake, blind[.stillness] == nil && keepAwake.contains(spec.pid)),
      ]
      for (cause, isSo) in states where isSo { specs[place].past.moments[cause] = awake }
    }
    guard canTellSockets else { return }
    let before = pairs
    pairs = connected
    for (pair, isPipe) in pairs.merging(before, uniquingKeysWith: { now, _ in now })
    where pairs[pair] == nil || before[pair] == nil {
      for one in pair.compactMap(\.self) {
        let contact = Contact(other: pair.first { $0 != one } ?? nil, isPipe: isPipe)
        change(one.pid) { [awake] in $0.past.contacts[contact] = awake }
      }
    }
  }

  /// The app is told what became of an order.
  mutating func tell(_ order: AutomaticCleanup.Order, left: Set<ProcessRecord.Key>) {
    asked.formUnion(left)
    cleanup.didCarryOut(order, left: left)
  }
}

// MARK: What others tell about it

extension RestlessMac {
  /// The Sessions their Harness tells about. One that has just been opened has no name yet.
  private var sessions: [Session] {
    windows.compactMap { window in
      guard let root = spec(window.pid) else { return nil }
      let isKnown = window.looksUntilKnown == 0
      return .make(
        isKnown ? window.name : "pid-\(window.pid)", root: root.record(at: awake),
        project: VerdictScene.storefront, state: isKnown ? window.state : .unknown,
        lastActivity: window.lastActivityAt, markers: isKnown ? ["ID": window.claims] : [:])
    }
  }

  /// What may be of a Session that has not told which one it is.
  private var unknownMarkers: [String: Set<String>] {
    guard windows.contains(where: { $0.looksUntilKnown > 0 }) else { return [:] }
    let known = windows.filter { $0.looksUntilKnown == 0 }.reduce(into: Set<String>()) {
      $0.formUnion($1.claims)
    }
    let all = Set(specs.compactMap(\.marker) + memory.lineage.values.map(\.session.value))
    let unknown = all.subtracting(known).filter { !$0.hasPrefix("pid-") }
    return unknown.isEmpty ? [:] : ["ID": unknown]
  }

  private var stillness: StillnessSigns? {
    guard blind[.stillness] == nil else { return nil }
    let counted = specs.filter { !$0.isUncounted }
    return StillnessSigns(
      calls: Dictionary(
        counted.map { ($0.pid, $0.calls(at: awake)) }, uniquingKeysWith: { first, _ in first }),
      keepAwake: keepAwake)
  }

  private var sockets: SocketTable {
    let hidden = blind[.oneProcess] == nil ? 0 : unreadable
    func port(_ pid: Int32) -> UInt16 { UInt16(3000 + pid) }
    var ends: [Connection] = []
    var pairs: [SocketLink] = []
    var pipes: [PipeEnd] = []
    for (place, link) in links.enumerated() {
      let own = UInt16(50_000 + place)
      let (one, other) = (UInt64(2 * place + 1), UInt64(2 * place + 2))
      guard let server = link.server else {
        ends.append(
          Connection(pid: link.client, localPort: own, remotePort: 443, peerIsThisMac: false))
        continue
      }
      switch link.way {
      case .port:
        ends += [
          Connection(
            pid: link.client, localPort: own, remotePort: port(server), peerIsThisMac: true),
          Connection(pid: server, localPort: port(server), remotePort: own, peerIsThisMac: true),
        ]
      case .unixSocket:
        pairs += [
          SocketLink(pid: link.client, socket: one, peer: other, isAccepted: false),
          SocketLink(pid: server, socket: other, peer: one, isAccepted: false),
        ]
      case .pipe:
        pipes += [
          PipeEnd(pid: link.client, pipe: one, peer: other, isWriting: true),
          PipeEnd(pid: server, pipe: other, peer: one, isWriting: false),
        ]
      }
    }
    let open = specs.filter { $0.pid != hidden && !$0.isZombie }
    return SocketTable(
      listeners: open.filter(\.program.hasPort).map {
        Listener(pid: $0.pid, port: port($0.pid), reach: .thisMac)
      },
      connections: ends.filter { $0.pid != hidden }, links: pairs.filter { $0.pid != hidden },
      datagramPorts: open.filter(\.isOpenToAll).map { DatagramPort(pid: $0.pid, port: 4000) },
      pipes: pipes.filter { $0.pid != hidden },
      unixListeners: Set(open.filter { $0.program.offer == .unixSocket }.map(\.pid)),
      unreadable: hidden == 0 ? [] : [hidden])
  }
}
