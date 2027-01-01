import Foundation

/// Something a Cleanup rule watches, as one look finds it.
struct CleanupCandidate {
  /// What tells it from others for as long as somebody watches it. Whatever joins it later is
  /// younger than what it began with.
  struct ID: Hashable {
    let rule: CleanupRule
    let oldest: ProcessRecord.Key?
  }

  let id: ID
  let finding: StaleFinding
  /// Everything that would end with it.
  let members: [ProcessRecord]
  let pids: Set<Int32>
  /// Whoever has started it, or was given it, still runs and would not end with it, the one right
  /// above it first.
  let starters: [ProcessRecord]
  /// What it is. Each of these alone keeps the rule from ending it, whatever it does.
  private(set) var standing: [AutomaticCleanup.Obstacle]
  /// Whether that already says whose it is.
  let isExplained: Bool
  /// What goes on with it right now although it does nothing itself. The time does not run
  /// meanwhile.
  let state: [AutomaticCleanup.Obstacle]
  /// Whether something in it has a marker of which nobody can tell right now whose it is.
  let isInDoubt: Bool
  /// How long it must have done nothing.
  let needed: Duration
  let signs: QuietTime.Signs
  /// Everything that was found or would end with that, and whose it is. Who is connected with it
  /// comes later.
  let circumstances: QuietTime.Circumstances

  var rule: CleanupRule { id.rule }

  /// Notes that somebody above it goes on in any case. An application, a Session or an engine up
  /// there is told about as that.
  mutating func stay(below starter: AutomaticCleanup.Obstacle) {
    if !isExplained { standing.insert(starter, at: 0) }
  }

  /// Whether somebody may need it at any time without a trace: an open Session or an engine that
  /// it is of or may be of, or whoever sends something to a port that is open to everybody. A
  /// marker that is in doubt only until a Session is known says nothing yet.
  var mayBeInUse: Bool {
    standing.contains {
      switch $0 {
      case .openSession, .engine, .datagramPort: true
      case .ownerUnknown: !isInDoubt
      default: false
      }
    }
  }
}

/// What one look tells about the candidates of the Cleanup rules.
struct CandidateIndex {
  /// Nobody can tell from here who uses one of these.
  private static let unjudgedKinds: Set<ProcessKind> = [
    .database, .container, .virtualMachine, .simulator,
  ]
  private static let harnesses = Set([HarnessID.claudeCode, .codex, .openCode].map(\.label))
  /// Every browser listens here for others that announce themselves.
  private static let multicastDNS: UInt16 = 5353
  /// However short a time a person has set, nobody can tell before that.
  private static let leastNeeded = Duration.seconds(60)

  let reading: Reading
  let memory: Memory
  let rules: CleanupRules
  let sockets: SocketTable?
  let stillness: StillnessSigns?
  let kept: Set<ProcessRecord.Key>?
  let planner: CleanupPlanner
  let now: Date
  let catalog: ProgramCatalog

  private let places: [Int32: LookIndex.Place]
  private let engines: [ProcessRecord]
  private let withPort: Set<Int32>

  init(
    reading: Reading, memory: Memory, rules: CleanupRules, sockets: SocketTable?,
    stillness: StillnessSigns?, kept: Set<ProcessRecord.Key>?, planner: CleanupPlanner, now: Date,
    catalog: ProgramCatalog
  ) {
    self.reading = reading
    self.memory = memory
    self.rules = rules
    self.sockets = sockets
    self.stillness = stillness
    self.kept = kept
    self.planner = planner
    self.now = now
    self.catalog = catalog
    places = LookIndex.places(in: reading.inventory)
    engines = reading.engines.compactMap { reading.tree.process($0.engine.root.pid) }
    withPort = Set(sockets?.listeners.map(\.pid) ?? [])
  }

  var tree: ProcessTree { reading.tree }

  func candidate(_ finding: StaleFinding, for rule: CleanupRule) -> CleanupCandidate {
    let members = planner.plan(for: finding.processes, in: tree).ending
    let pids = Set(members.map(\.pid))
    let above = members.flatMap { tree.ancestors(of: $0.pid) }
      .filter { $0.pid > 1 && !pids.contains($0.pid) }
    let listening = listening(among: members)
    let isInDoubt = members.contains(where: isInDoubt)
    let running = finding.processes.filter { tree.process($0.pid)?.key == $0 }
    let all = Set(members.map(\.key) + running)
    let owner = whose(members, below: above, in: finding)
    return CleanupCandidate(
      id: CleanupCandidate.ID(
        rule: rule, oldest: all.min { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }),
      finding: finding, members: members, pids: pids, starters: above,
      standing: owner + what(members, in: finding, for: rule, listening: listening),
      isExplained: !owner.isEmpty,
      state: state(of: members), isInDoubt: isInDoubt,
      needed: needed(by: rule, for: members, areListening: !listening.isEmpty),
      signs: signs(of: members, listening: listening, isInDoubt: isInDoubt),
      circumstances: QuietTime.Circumstances(
        members: all, starters: Set(above.map(\.key)),
        owners: isInDoubt ? nil : owners(of: members)))
  }

  func name(of process: ProcessRecord) -> String { program(process).name }

  private func program(_ process: ProcessRecord) -> Program { catalog.program(of: process) }

  func kind(of process: ProcessRecord) -> ProcessKind {
    places[process.pid]?.attributed.kind ?? catalog.kind(of: process)
  }

  /// Whether nothing but its folder tells whose a process is.
  func isKnownByFolder(_ process: ProcessRecord) -> Bool {
    places[process.pid]?.attributed.isOrphan == false
  }

  /// Whether a process works right now, or did a moment ago.
  func isWorking(_ process: ProcessRecord) -> Bool {
    RecentWork([memory.idleTime(of: process.key, now: now)], now: now).isWorking
  }

  /// Whether macOS does not say who is connected with a part of it.
  func isUnreadable(_ candidate: CleanupCandidate) -> Bool {
    sockets?.unreadable.isDisjoint(with: candidate.pids) == false
  }

  // MARK: What it is

  /// Why it is not there for a rule to end, by whose it is.
  private func whose(
    _ members: [ProcessRecord], below above: [ProcessRecord], in finding: StaleFinding
  ) -> [AutomaticCleanup.Obstacle] {
    [
      isKept(members + above, or: finding) ? .kept : nil,
      owner(of: members),
      application(around: members, below: above),
    ].compactMap(\.self)
  }

  /// The same by what it is.
  private func what(
    _ members: [ProcessRecord], in finding: StaleFinding, for rule: CleanupRule,
    listening: Set<Int32>
  ) -> [AutomaticCleanup.Obstacle] {
    [
      unjudged(among: members)
        ?? (members.contains { listening.contains($0.pid) && isUnknown($0, in: finding.project) }
          ? .mayBeDatabase : nil),
      devServer(among: members, for: rule),
      members.contains(where: \.hasTerminal) ? .terminal : nil,
      whatStays(in: finding).map { .hasToStay($0) },
      datagramPort(of: Set(members.map(\.pid))).map { .datagramPort($0) },
    ].compactMap(\.self)
  }

  /// That somebody who has started something is left when that ends.
  func starter(_ process: ProcessRecord) -> AutomaticCleanup.Obstacle {
    let interpreter = catalog.facts(about: process).interpreter
    return .starter(
      name: name(of: process),
      isShell: interpreter.map(ProgramCatalog.shells.contains) ?? false)
  }

  /// Whoever keeps something keeps what runs in it as well.
  private func isKept(_ processes: [ProcessRecord], or finding: StaleFinding) -> Bool {
    guard let kept, !kept.isEmpty else { return false }
    return processes.contains { kept.contains($0.key) }
      || finding.processes.contains(where: kept.contains)
  }

  private func owner(of members: [ProcessRecord]) -> AutomaticCleanup.Obstacle? {
    let known = members.compactMap { places[$0.pid] }
    if let session = known.lazy.compactMap(\.session).first {
      return .openSession(title: session.displayTitle)
    }
    if let engine = known.lazy.compactMap(\.engine).first { return .engine(title: engine.title) }
    if known.contains(where: { isOwnerUnknown($0.attributed) }) { return .ownerUnknown }
    return known.contains { $0.attributed.isOrphan && $0.attributed.formerSession == nil }
      ? .unseenSession : nil
  }

  private func owners(
    of members: [ProcessRecord]
  ) -> [ProcessRecord.Key: QuietTime.Circumstances.Owner] {
    var owners: [ProcessRecord.Key: QuietTime.Circumstances.Owner] = [:]
    for process in members {
      guard let place = places[process.pid] else { continue }
      owners[process.key] = QuietTime.Circumstances.Owner(
        session: place.session?.id ?? place.attributed.formerSession,
        hasOutlivedIt: place.attributed.isOrphan, engine: place.engine?.root,
        isUnknown: isOwnerUnknown(place.attributed))
    }
    return owners
  }

  private func isOwnerUnknown(_ attributed: AttributedProcess) -> Bool {
    let process = attributed.process
    // Those whose own marker is in doubt are told about for as long as that lasts.
    if attributed.isOwnerUnknown { return !isInDoubt(process) }
    // Whatever an engine starts has the marker the engine was started with. The Session of that
    // may be over, and the engine works for others. That it was seen in that Session says no more,
    // because its marker is enough for that.
    return !process.markers.isEmpty && process.ownMarkers(besides: engines).isEmpty
  }

  private func isInDoubt(_ process: ProcessRecord) -> Bool {
    process.markers.contains { reading.unknownMarkers[$0]?.contains($1) == true }
  }

  /// What an application has started may be a part of it wherever it lies.
  private func application(
    around members: [ProcessRecord], below above: [ProcessRecord]
  ) -> AutomaticCleanup.Obstacle? {
    for process in members + above where catalog.facts(about: process).application != nil {
      return .application(name: name(of: process))
    }
    if members.contains(where: \.isInDock) { return .dockIcon }
    if members.contains(where: isListedAsApplication) { return .listedAsApplication }
    return above.first { $0.isInDock || isListedAsApplication($0) }
      .map { .application(name: name(of: $0)) }
  }

  /// Whether macOS takes it for an application. It does so with a test browser that nobody sees.
  private func isListedAsApplication(_ process: ProcessRecord) -> Bool {
    process.isListedAsApplication && !SystemPlaces.isTestBrowser(process.executablePath)
  }

  private func unjudged(among members: [ProcessRecord]) -> AutomaticCleanup.Obstacle? {
    if let kind = members.lazy.map(kind).first(where: Self.unjudgedKinds.contains) {
      return .kind(kind)
    }
    if members.contains(where: { ProgramCatalog.onlyInMemory.contains(program($0).label) }) {
      return .onlyInMemory
    }
    let harness = members.first { process in
      let place = places[process.pid]
      // A Session or an engine that is known is told about as what it is.
      return place?.session == nil && place?.engine == nil
        && (kind(of: process) == .harness || Self.harnesses.contains(name(of: process)))
    }
    if let harness { return .harness(name: name(of: harness)) }
    return members.contains { catalog.facts(about: $0).soundsLikeDatabase } ? .mayBeDatabase : nil
  }

  /// Whether nothing tells what a process is. When it waits for others to connect, it may keep
  /// what they send it, and no list of names is ever complete.
  ///
  /// What a person or an agent has written or built in the Project is not meant: that is a dev
  /// server of theirs, and it begins anew each time they start it.
  private func isUnknown(_ process: ProcessRecord, in project: Project?) -> Bool {
    let facts = catalog.facts(about: process)
    // A named Java class has no file origin to check. A jar does, as do installed scripts.
    let watchesFile = facts.watchOnly && (facts.interpreter != "java" || facts.script != nil)
    let needsOrigin = facts.note == nil && (kind(of: process) == .other || watchesFile)
    switch facts.resolution {
    case .executable:
      return needsOrigin && !SystemPlaces.isPartOfMacOS(process.executablePath)
        && !isMade(process.executablePath, in: project)
    case .script(let hasKeys):
      // A script without a key is a file of somebody's own, wherever it lies.
      return needsOrigin && hasKeys && !(facts.script.map { isMade($0, in: project) } ?? false)
    case .inlineCode: return false
    // Knowing the interpreter or that it watches files says nothing about the listener.
    case .unresolved: return true
    }
  }

  /// Whether a file was made in the Project and did not come with a package. `go run` builds into
  /// a folder outside of it.
  private func isMade(_ path: String, in project: Project?) -> Bool {
    if path.split(separator: "/").contains(where: { $0.hasPrefix("go-build") }) { return true }
    guard let project, !ProgramCatalog.isTooWide(project) else { return false }
    return SystemPlaces.lies(path, in: project.root) && !CommandShape.isInstalled(path)
  }

  private func devServer(
    among members: [ProcessRecord], for rule: CleanupRule
  ) -> AutomaticCleanup.Obstacle? {
    guard rule != .idleDevServers, !rules.enabled.contains(.idleDevServers) else { return nil }
    return members.first { kind(of: $0) == .devServer }.map { .devServer(name: name(of: $0)) }
  }

  /// Why something in the finding, or something it has started, has to stay.
  private func whatStays(in finding: StaleFinding) -> CleanupPlan.Reason? {
    for process in finding.processes.compactMap({ tree.process($0.pid) }) {
      let all = [process] + tree.descendants(of: process.pid)
      if let reason = all.lazy.compactMap(planner.refusal).first { return reason }
    }
    return nil
  }

  // MARK: What it does

  private func state(of members: [ProcessRecord]) -> [AutomaticCleanup.Obstacle] {
    let keepsAwake = members.contains { stillness?.keepAwake.contains($0.pid) == true }
    return [
      members.contains(where: \.isSuspended) ? .suspended : nil,
      isWaiting(in: members) ? .waits : nil,
      keepsAwake ? .keepsAwake : nil,
    ].compactMap(\.self)
  }

  /// Whether one of them has asked another one to tell it when a time has passed. One that has
  /// nobody left to tell is like anything else.
  private func isWaiting(in members: [ProcessRecord]) -> Bool {
    let pids = Set(members.map(\.pid))
    return members.contains { process in
      ProgramCatalog.sleepers.contains(name(of: process))
        && tree.parent(of: process.pid).map { pids.contains($0.pid) } == true
    }
  }

  private func datagramPort(of pids: Set<Int32>) -> UInt16? {
    sockets?.datagramPorts.first { pids.contains($0.pid) && $0.port != Self.multicastDNS }?.port
  }

  /// Those that wait for others to connect. The port a test tool steers its browser through makes
  /// no server of that.
  private func listening(among members: [ProcessRecord]) -> Set<Int32> {
    guard let sockets else { return [] }
    return Set(
      members.filter { process in
        sockets.unixListeners.contains(process.pid)
          || withPort.contains(process.pid) && !SystemPlaces.isTestBrowser(process.executablePath)
      }.map(\.pid))
  }

  private func needed(
    by rule: CleanupRule, for members: [ProcessRecord], areListening: Bool
  ) -> Duration {
    let isServer = areListening || members.contains { kind(of: $0) == .devServer }
    let time =
      switch rule {
      case .idleDevServers: rules.devServersAfter
      case .leftovers where isServer: max(rules.leftoversAfter, rules.devServersAfter)
      case .leftovers: rules.leftoversAfter
      }
    return max(time, Self.leastNeeded)
  }

  private func signs(
    of members: [ProcessRecord], listening: Set<Int32>, isInDoubt: Bool
  ) -> QuietTime.Signs {
    let totals = members.map { process in
      let calls = stillness?.calls[process.pid]
      return (
        process.pid,
        QuietTime.Totals(cpu: process.cpuTime, collected: process.collectedCPUTime, calls: calls)
      )
    }
    let isKnown = sockets != nil && stillness != nil
    return QuietTime.Signs(
      totals: Dictionary(totals, uniquingKeysWith: { first, _ in first }), rest: rest(of: members),
      details: isKnown
        ? QuietTime.Details(
          browsers: browsers(among: members), listening: listening,
          callsAtRest: callsAtRest(of: members)) : nil,
      counts: kept != nil && !isInDoubt)
  }

  private func callsAtRest(of members: [ProcessRecord]) -> [Int32: Int] {
    let calls = members.map { ($0.pid, catalog.callsAtRest(of: $0)) }.filter { $0.1 > 0 }
    return Dictionary(calls, uniquingKeysWith: { first, _ in first })
  }

  /// How long ago the last of them worked. Nil when one still does, and when nobody watches one.
  private func rest(of members: [ProcessRecord]) -> Duration? {
    var latest = Date.distantPast
    for process in members {
      guard case .idle(let since, _) = memory.idleTime(of: process.key, now: now) else {
        return nil
      }
      latest = max(latest, since)
    }
    return max(.zero, .seconds(now.timeIntervalSince(latest)))
  }

  /// The first process of the test browser each one is a part of.
  private func browsers(among members: [ProcessRecord]) -> [Int32: Int32] {
    let browsers = Set(
      members.filter { SystemPlaces.isTestBrowser($0.executablePath) }.map(\.pid))
    var first: [Int32: Int32] = [:]
    for pid in browsers {
      let above = tree.ancestors(of: pid).prefix { browsers.contains($0.pid) }
      first[pid] = above.last?.pid ?? pid
    }
    return first
  }
}
