import AAMCore
import Foundation

/// A made-up Mac that is looked at again and again while Cleanup rules are on.
///
/// Unless a test says otherwise both rules are on and nothing stands in their way: what runs has
/// done nothing for hours, is connected with nobody, and the app offers it to a person as well.
struct WatchedMac {
  typealias Scene = VerdictScene
  typealias Judgement = AutomaticCleanup.Judgement
  typealias Obstacle = AutomaticCleanup.Obstacle

  /// What the app offers a person at each look.
  enum Offer {
    /// Whatever a rule may take, so that nothing but the rule itself can stop it.
    case everything
    case nothing
    /// What it really would.
    case whatCanGo
  }

  var processes: [ProcessRecord]
  var sessions: [Session] = []
  var engines: [Engine] = []
  var memory = Memory.empty
  var unknownMarkers: [String: Set<String>] = [:]
  var labels: [Int32: String] = [:]
  /// What works for another process than the one that started it.
  var parents: [Int32: Int32] = [:]
  var sockets: SocketTable? = SocketTable()
  /// Nil when macOS does not say who keeps it awake.
  var keepAwake: Set<Int32>? = []
  /// How often each process has called the system by now, where that is known.
  var calls: [Int32: Int?] = [:]
  /// What somebody has stopped for the time being.
  var suspended: Set<Int32> = []
  /// Whether what they did in the last seconds has been added to their Idle time.
  var isIdleTimeKnown = true
  /// Nil when it could not be read what a person keeps.
  var kept: Set<ProcessRecord.Key>? = []
  /// The app is one of these, or runs in one of them.
  var protected: Set<Int32> = []
  var offer = Offer.everything
  var canNotify = true
  /// What the rules have to judge, instead of what is found.
  var given: [StaleFinding]?
  var rules = CleanupRules(enabled: Set(CleanupRule.allCases))
  var thresholds = StaleThresholds()
  var cleanup = AutomaticCleanup()

  /// What each process is was worked out once, as the app does it. That saves most of the time.
  private var catalog = ProgramCatalog.standard
  /// What each process and its finished children have used besides what their records say.
  private var own: [Int32: Duration] = [:]
  private var collected: [Int32: Duration] = [:]
  private var workedAt: [Int32: Date] = [:]
  /// What the next look finds out about: how long before it each of them has stopped working.
  private var hasWorked: [Int32: TimeInterval] = [:]
  private(set) var now = Scene.now
  private(set) var awake = Duration.seconds(100_000)
  /// How long somebody has looked, without the time the Mac slept.
  private(set) var watched: TimeInterval = 0
  private var hasLooked = false

  init(_ processes: ProcessRecord..., title: String? = nil) {
    self.processes = processes
    let end = Scene.ago(hours: 5, minutes: 2)
    memory.sessions[Scene.gone] = Memory.PastSession(
      project: Project(root: Scene.storefront), title: title, markers: ["ID": [Scene.gone.value]],
      lastSeenAt: end, endedAt: end)
  }

  /// The same Mac with something changed.
  func with(_ change: (inout WatchedMac) -> Void) -> WatchedMac {
    var mac = self
    change(&mac)
    return mac
  }

  // MARK: Who is on it

  static let node = "/opt/bin/node"
  /// A script of a Session that has ended. A rule takes it after half an hour.
  static let script = ProcessRecord.make(
    200, path: node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront,
    markers: Scene.markerOfGone)
  /// A dev server of the same Session. A rule takes it after eight hours.
  static let server = ProcessRecord.make(
    210, path: node, arguments: ["node", "scripts/dev.mjs"], cwd: Scene.storefront,
    markers: Scene.markerOfGone)

  static var leftover: WatchedMac { WatchedMac(script) }
  static var devServer: WatchedMac { WatchedMac(server) }

  // MARK: What happens on it

  mutating func use(_ pid: Int32, cpu: Duration = .zero, calls more: Int = 0) {
    own[pid, default: .zero] += cpu
    if more != 0, let known = calls[pid, default: 0] { calls[pid] = known + more }
  }

  /// A child has started and ended since the last look.
  mutating func finishChild(of pid: Int32, cpu: Duration = .milliseconds(1)) {
    collected[pid, default: .zero] += cpu
  }

  /// It works hard enough to be busy, and is seen to at the next look.
  mutating func work(_ pid: Int32) {
    use(pid, cpu: .seconds(1), calls: 5000)
    isSeenWorking(pid)
  }

  /// The next look finds out that it has worked, whatever its counters say.
  ///
  /// - Parameter seconds: How long that is over by then. It still works when that is hardly any.
  mutating func isSeenWorking(_ pid: Int32, until seconds: TimeInterval = 0) {
    hasWorked[pid] = seconds
  }

  mutating func end(_ pid: Int32) {
    processes.removeAll { $0.pid == pid }
  }

  /// An engine runs that a window has started, and whatever it starts has the marker of that.
  mutating func startEngine(marked markers: [String: String]) {
    let engine = ProcessRecord.make(
      50, path: "/opt/bin/opencode", arguments: RandomMac.service, markers: markers)
    processes.append(engine)
    engines = [Engine(root: engine.key, harness: .openCode, comesBack: true)]
  }

  /// A client on this Mac connects to a server, besides whoever is connected already.
  mutating func connect(_ client: Int32, to server: Int32) {
    let pairs = (sockets?.pairs ?? []) + [(client, server)]
    sockets = .connecting(pairs)
  }

  mutating func disconnect() { sockets = .connecting([]) }

  // MARK: Looking

  /// Takes the next look.
  ///
  /// - Parameters:
  ///   - seconds: How long the Mac was awake since the one before.
  ///   - asleep: How long it slept besides.
  @discardableResult
  mutating func look(after seconds: TimeInterval = 10, asleep: TimeInterval = 0) -> Judgement {
    if hasLooked {
      now += seconds + asleep
      awake += .seconds(seconds)
      watched += seconds
    }
    hasLooked = true
    let running = processes.map(record)
    catalog.learn(running)
    let reading = Reading.of(
      running, at: now, awake: awake, sessions: sessions, engines: engines, memory: memory,
      parents: parents, unknownMarkers: unknownMarkers, catalog: catalog)
    let known = knownMemory(of: reading)
    let launch = LaunchState(readAt: now, person: .init(labelByPID: labels))
    let stale = StalenessRules(ownUser: 501, thresholds: thresholds, catalog: catalog)
    let candidates =
      given
      ?? stale.candidates(
        for: rules.enabled, in: reading, memory: known, launch: launch, now: now
      ).findings
    let planner = CleanupPlanner(ownUser: 501, protected: protected)
    let offered: Set<ProcessRecord.Key> =
      switch offer {
      case .everything: Set(reading.snapshot.processes.map(\.key))
      case .nothing: []
      case .whatCanGo:
        Set(
          ProcessProfiler(
            reading: reading, usage: Usage([:]), memory: known,
            findings: stale.findings(in: reading, memory: known, launch: launch, now: now),
            facts: MachineFacts(
              sockets: sockets, launch: launch, keepAwake: keepAwake, mayRunMachines: [],
              kept: (kept ?? []).map { Kept(key: $0, name: "kept", since: now) }),
            planner: planner, now: now, catalog: catalog
          ).canGo.flatMap(\.processes))
      }
    return cleanup.judge(
      candidates, offered: offered, thresholds: thresholds, rules: rules, reading: reading,
      memory: known, sockets: sockets, stillness: stillness, kept: kept, planner: planner,
      canNotify: canNotify, now: now, catalog: catalog)
  }

  /// Goes on looking for so many minutes, or until something is to end.
  ///
  /// - Parameter meanwhile: What happens before each look.
  @discardableResult
  mutating func rest(
    minutes: Double, every seconds: TimeInterval = 60,
    while meanwhile: (inout WatchedMac) -> Void = { _ in }
  ) -> Judgement {
    var judgement = hasLooked ? Judgement() : look()
    let end = watched + minutes * 60
    while watched < end - 0.001, judgement.order == nil {
      meanwhile(&self)
      judgement = look(after: min(seconds, end - watched))
    }
    return judgement
  }

  private var stillness: StillnessSigns? {
    keepAwake.map { keepAwake in
      var known: [Int32: Int] = [:]
      for process in processes { known[process.pid] = calls[process.pid, default: 0] }
      return StillnessSigns(calls: known, keepAwake: keepAwake)
    }
  }

  private func record(_ process: ProcessRecord) -> ProcessRecord {
    process.having(
      used: process.cpuTime + own[process.pid, default: .zero],
      collected: process.collectedCPUTime + collected[process.pid, default: .zero],
      isSuspended: suspended.contains(process.pid))
  }

  /// Everybody was watched all the time and has done nothing since hours before the first look,
  /// but for those that a test lets work.
  private mutating func knownMemory(of reading: Reading) -> Memory {
    var known = memory
    known.activityAsOf = isIdleTimeKnown ? now : now - 5
    for (pid, seconds) in hasWorked { workedAt[pid] = now - seconds }
    hasWorked = [:]
    for process in reading.snapshot.processes where process.userID == 501 {
      known.activity[process.key] = Memory.Activity(
        lastBusyAt: workedAt[process.pid] ?? Scene.ago(hours: 3, minutes: 2), isExact: true)
    }
    return known
  }
}

extension AutomaticCleanup.Judgement {
  /// The processes that are to end. None when nothing is.
  var ending: [Int32] { order?.targets.map(\.pid) ?? [] }

  /// Why the finding with this process is left. Nil when it is not among those that are.
  func obstacles(to pid: Int32) -> [AutomaticCleanup.Obstacle]? {
    held.first { $0.finding.processes.contains { $0.pid == pid } }?.obstacles
  }
}

extension SocketTable {
  /// Who is connected to a port of whom, as `connecting` has made it.
  fileprivate var pairs: [(client: Int32, server: Int32)] {
    listeners.flatMap { listener in
      connections.filter { $0.remotePort == listener.port }.map { ($0.pid, listener.pid) }
    }
  }
}

extension ProcessRecord {
  /// The same process after it has used so much.
  func having(used cpu: Duration, collected: Duration, isSuspended: Bool) -> ProcessRecord {
    ProcessRecord(
      pid: pid, parentPID: parentPID, groupID: groupID, userID: userID, startedAt: startedAt,
      executablePath: executablePath, arguments: arguments, workingDirectory: workingDirectory,
      cpuTime: cpu, residentBytes: residentBytes, isZombie: isZombie, hasTerminal: hasTerminal,
      markers: markers, collectedCPUTime: collected, footprintBytes: footprintBytes, disk: disk,
      ignoresPoliteRequest: ignoresPoliteRequest, countsChildrenTwice: countsChildrenTwice,
      isInDock: isInDock, isListedAsApplication: isListedAsApplication, isSuspended: isSuspended)
  }
}
