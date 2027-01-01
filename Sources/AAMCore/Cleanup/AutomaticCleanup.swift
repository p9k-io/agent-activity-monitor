import Foundation

/// Decides at every look what the Cleanup rules a person has switched on may end.
///
/// A rule ends processes while nobody is looking, so everything that speaks against it holds it
/// back, and what the app does not know speaks against it as well. It carries nothing out itself.
public struct AutomaticCleanup: Sendable {
  /// What is to end now.
  public struct Order: Sendable, Equatable {
    public let takenAt: Date
    /// What each rule has found.
    public let findings: [CleanupRule: [StaleFinding]]
    /// All of it, each process before those it has started.
    public let targets: [ProcessRecord]

    /// How long it holds. After that the Mac may have slept, and nobody knows what has changed.
    private static let lifetime: TimeInterval = 5

    /// Whether it still holds. One from the future was given before somebody has set the clock back,
    /// so nobody can tell how old it is.
    public func isFresh(at now: Date) -> Bool {
      (0...Self.lifetime).contains(now.timeIntervalSince(takenAt))
    }
  }

  /// Something a rule watches and leaves alone.
  public struct Held: Sendable, Equatable {
    public let finding: StaleFinding
    public let rule: CleanupRule
    /// Everything that speaks against it. What a person should know most comes first.
    public let obstacles: [Obstacle]
  }

  /// Why no rule ends anything right now.
  public enum Pause: Sendable, Equatable {
    /// Nobody would learn what was ended.
    case notificationsOff
    /// The same may be true, and macOS does not say.
    case notificationsUnknown
    /// Nobody can tell what a person has chosen to keep, or what did not exit when it was asked to.
    case dataUnavailable
  }

  public struct Judgement: Sendable, Equatable {
    public var order: Order?
    public var held: [Held]
    public var pause: Pause?

    public init(order: Order? = nil, held: [Held] = [], pause: Pause? = nil) {
      self.order = order
      self.held = held
      self.pause = pause
    }
  }

  /// A candidate with how long it has been quiet.
  private struct Watched {
    var candidate: CleanupCandidate
    /// Whether it is no candidate right now, only because nobody can tell whose it is.
    let isInDoubt: Bool
    var company = Company()
    var quiet: QuietTime?

    var length: Duration { quiet?.length ?? .zero }

    func has(_ process: ProcessRecord.Key) -> Bool {
      candidate.circumstances.members.contains(process)
    }
  }

  /// Whom a candidate has to do with at one look.
  private struct Company {
    /// Who is connected with it and does not end with it in any case.
    var outsiders = Peers()
    /// Who is connected with it and may end as well.
    var partners: Set<Int32> = []
    /// Who has started it, still runs and may end as well, the one right above it first.
    var starters: [ProcessRecord] = []
    /// Everybody else each of its processes is connected with, for those that are. Nil when nobody
    /// has read that.
    var contacts: [ProcessRecord.Key: Set<ProcessRecord.Key>]?
  }

  /// More processes than this are not ended at once. Nobody expects that of a rule.
  private static let most = 50
  /// The least time from one order to the next.
  private static let betweenOrders = Duration.seconds(60)
  /// For how long somebody must have looked again after the Mac has slept, and after the start.
  private static let afterGap = Duration.seconds(600)

  private var clock = LookClock()
  private var watched: [CleanupCandidate.ID: (finding: StaleFinding, quiet: QuietTime)] = [:]
  /// What was asked to exit and did not. Nothing is taken out again: a look may miss a process that
  /// still runs, and no other one ever has the same key.
  private var stubborn: Set<ProcessRecord.Key> = []
  /// When the last order was given, by the time somebody has looked.
  private var orderedAt: Duration?

  public init() {}

  /// Whom the next look has to ask about: everybody who was a candidate at this one, or would have
  /// been one if somebody could tell whose it is.
  public var watching: [Int32] { Set(watched.values.flatMap(\.quiet.pids)).sorted() }

  /// Takes one look. It has to be told about every look, or it takes the time in between for one
  /// in which nobody looked.
  ///
  /// - Parameters:
  ///   - candidates: What `StalenessRules` has found for the rules that are on.
  ///   - offered: What the app offers a person at this very look: the processes of the findings
  ///     that can go.
  ///   - stillness: The signs of everything that was a candidate at the look before.
  ///   - kept: What a person has chosen to keep. Nil when that could not be read.
  ///   - canNotify: Whether macOS shows what the app has to say.
  public mutating func judge(
    _ candidates: [StaleFinding], offered: Set<ProcessRecord.Key>, thresholds: StaleThresholds,
    rules: CleanupRules, reading: Reading, memory: Memory, sockets: SocketTable?,
    stillness: StillnessSigns?, kept: Set<ProcessRecord.Key>?, planner: CleanupPlanner,
    canNotify: Bool, now: Date, catalog: ProgramCatalog = .standard
  ) -> Judgement {
    clock.look(at: reading.snapshot)
    guard !rules.enabled.isEmpty else {
      watched = [:]
      return Judgement()
    }

    let index = CandidateIndex(
      reading: reading, memory: memory, rules: rules, sockets: sockets, stillness: stillness,
      kept: kept, planner: planner, now: now, catalog: catalog)
    var all = all(among: candidates, in: index)
    let limits = connect(&all, in: index)
    follow(&all, within: limits, in: index)
    watched = Dictionary(
      all.compactMap { one in
        one.quiet.map { (one.candidate.id, (one.candidate.finding, $0)) }
      }, uniquingKeysWith: { first, _ in first })

    let offer = Offer(offered: offered, thresholds: thresholds, index: index)
    let (going, held) = choose(among: all, offer: offer, in: index)
    var judgement = Judgement(
      held: held, pause: kept == nil ? .dataUnavailable : canNotify ? nil : .notificationsOff)
    guard judgement.pause == nil, !going.isEmpty, Self.isIdleTimeKnown(memory, at: reading),
      orderedAt.map({ clock.watched - $0 >= Self.betweenOrders }) ?? true
    else { return judgement }
    orderedAt = clock.watched
    judgement.order = Order(
      takenAt: now,
      findings: Dictionary(grouping: going, by: \.rule).mapValues { $0.map(\.finding) },
      targets: targets(of: going, in: index))
    return judgement
  }

  /// Whether what everybody has done until this look counts in their Idle time. It is worked out
  /// every few seconds, and some work shows nowhere else: whoever reads a file that is mapped into
  /// memory makes no call and needs hardly any CPU time.
  private static func isIdleTimeKnown(_ memory: Memory, at look: Reading) -> Bool {
    memory.activityAsOf.map { $0 >= look.snapshot.takenAt } ?? false
  }

  /// What was asked to exit and did not. It is left to a person from now on.
  public mutating func didCarryOut(_ order: Order, left: Set<ProcessRecord.Key>) {
    leaveToPerson(left)
  }

  /// The same for what did not exit before the app was started again.
  public mutating func leaveToPerson(_ processes: Set<ProcessRecord.Key>) {
    stubborn.formUnion(processes)
  }

  // MARK: What has been going on

  /// Every candidate, and whatever would be one if somebody could tell whose it is.
  private func all(among findings: [StaleFinding], in index: CandidateIndex) -> [Watched] {
    var all: [Watched] = []
    var known: Set<CleanupCandidate.ID> = []
    for finding in findings {
      guard let rule = CleanupRule(for: finding), index.rules.enabled.contains(rule) else {
        continue
      }
      let candidate = index.candidate(finding, for: rule)
      guard known.insert(candidate.id).inserted else { continue }
      all.append(Watched(candidate: candidate, isInDoubt: false))
    }
    // Until a Session that has just started is known, what others have left behind may be its own.
    for (id, before) in watched
    where !known.contains(id) && index.rules.enabled.contains(id.rule) {
      let candidate = index.candidate(before.finding, for: id.rule)
      guard candidate.id == id, candidate.isInDoubt else { continue }
      all.append(Watched(candidate: candidate, isInDoubt: true))
    }
    return all
  }

  /// Finds out who has started whom and who is connected with whom.
  ///
  /// - Returns: Two of them each time, both of which may end. The first has been quiet for no longer
  ///   than the second, because it is connected with that, or takes it along when it ends.
  private func connect(_ all: inout [Watched], in index: CandidateIndex) -> [(Int, Int)] {
    let mayEnd = Set(
      all.lazy.map(\.candidate).filter(\.standing.isEmpty).flatMap(\.pids))
    for place in all.indices {
      let starters = all[place].candidate.starters
      if let starter = starters.first(where: { !mayEnd.contains($0.pid) }) {
        all[place].candidate.stay(below: index.starter(starter))
      }
      all[place].company.starters = starters.filter { mayEnd.contains($0.pid) }
    }

    var places: [Int32: [Int]] = [:]
    for (place, one) in all.enumerated() where one.candidate.standing.isEmpty {
      for pid in one.candidate.pids { places[pid, default: []].append(place) }
    }
    var limits: [(Int, Int)] = []
    for (place, one) in all.enumerated() where one.candidate.standing.isEmpty {
      let around = Set(one.company.starters.flatMap { places[$0.pid] ?? [] })
      limits += around.map { ($0, place) }
    }
    guard let sockets = index.sockets else { return limits }
    for place in all.indices {
      var peers = sockets.peers(of: all[place].candidate.pids, countingPipes: true)
      let partners = peers.pids.filter { places[$0] != nil }
      peers.pids.subtract(partners)
      all[place].company.outsiders = peers
      all[place].company.partners = partners
      all[place].company.contacts = contacts(of: all[place].candidate, by: sockets, in: index)
      if all[place].candidate.standing.isEmpty {
        limits += partners.flatMap { places[$0] ?? [] }.flatMap { [(place, $0), ($0, place)] }
      }
    }
    return limits
  }

  /// Whom each process of a candidate is connected with, besides the others in there: what they
  /// have to do with each other concerns nobody else.
  private func contacts(
    of candidate: CleanupCandidate, by sockets: SocketTable, in index: CandidateIndex
  ) -> [ProcessRecord.Key: Set<ProcessRecord.Key>] {
    var contacts: [ProcessRecord.Key: Set<ProcessRecord.Key>] = [:]
    for process in candidate.members {
      let others = sockets.peers(of: [process.pid], countingPipes: true).pids
        .subtracting(candidate.pids).compactMap(index.tree.process)
      if !others.isEmpty { contacts[process.key] = Set(others.map(\.key)) }
    }
    return contacts
  }

  /// Adds this look to how long each of them has been quiet.
  ///
  /// - Parameter limits: Two of them each time, the first of which has been quiet for no longer than
  ///   the second.
  private func follow(
    _ all: inout [Watched], within limits: [(Int, Int)], in index: CandidateIndex
  ) {
    for place in all.indices {
      let (candidate, company) = (all[place].candidate, all[place].company)
      var circumstances = candidate.circumstances
      circumstances.connected = company.contacts
      let isInUse =
        candidate.mayBeInUse || !candidate.state.isEmpty || !company.outsiders.isEmpty
        || index.isUnreadable(candidate)
      if var quiet = watched[candidate.id]?.quiet {
        quiet.follow(candidate.signs, in: circumstances, isInUse: isInUse, at: clock)
        all[place].quiet = quiet
      } else {
        all[place].quiet = QuietTime(
          candidate.signs, in: circumstances, isInUse: isInUse, at: clock)
      }
    }
    // Whoever uses something keeps it in use, also through others, and so does what runs in it.
    var isSettled = false
    while !isSettled {
      isSettled = true
      for (one, other) in limits {
        let most = all[other].length
        guard all[one].length > most else { continue }
        all[one].quiet?.shorten(to: most)
        isSettled = false
      }
    }
  }

  // MARK: What may end

  /// The most that can end now without anybody being left who was connected with it, and why each
  /// of the others stays.
  private func choose(
    among all: [Watched], offer: Offer, in index: CandidateIndex
  ) -> (going: [CleanupCandidate], held: [Held]) {
    let restless = Set(
      all.filter { $0.quiet?.isNeverStill(at: clock) == true }.flatMap(\.candidate.pids))
    var obstacles = all.map { self.obstacles(to: $0, besides: restless, offer: offer, in: index) }
    var going = all.indices.filter { !all[$0].isInDoubt && obstacles[$0].isEmpty }
    var ending: Set<ProcessRecord.Key> = []
    while true {
      ending = Set(going.flatMap { all[$0].candidate.circumstances.members })
      let free = going.filter { tie(of: all[$0], besides: ending, in: index) == nil }
      if free.count == going.count { break }
      going = free
    }
    for place in all.indices where obstacles[place].isEmpty {
      if let tie = tie(of: all[place], besides: ending, in: index) { obstacles[place] = [tie] }
    }
    let count = targets(of: going.map { all[$0].candidate }, in: index).count
    if count > Self.most {
      for place in going { obstacles[place] = [.tooMany(count)] }
      going = []
    }
    let held = all.indices.filter { !all[$0].isInDoubt && !obstacles[$0].isEmpty }.map { place in
      let candidate = all[place].candidate
      return Held(
        finding: candidate.finding, rule: candidate.rule, obstacles: obstacles[place])
    }
    return (going.map { all[$0].candidate }, held)
  }

  private func targets(
    of candidates: [CleanupCandidate], in index: CandidateIndex
  ) -> [ProcessRecord] {
    index.planner.plan(for: candidates.flatMap(\.finding.processes), in: index.tree).targets
  }

  /// Everything about a candidate itself that speaks against ending it.
  ///
  /// - Parameter restless: The processes that do a little again and again.
  private func obstacles(
    to one: Watched, besides restless: Set<Int32>, offer: Offer, in index: CandidateIndex
  ) -> [Obstacle] {
    let candidate = one.candidate
    var obstacles = candidate.standing
    if candidate.isInDoubt { obstacles.append(.ownerUnknown) }
    if stubborn.contains(where: one.has) { obstacles.append(.didNotExit) }
    obstacles += candidate.state
    if let text = connection(by: one.company.outsiders, in: index) {
      obstacles.append(.connected(text, isWorking: false))
    }
    let working = one.company.partners.sorted().compactMap(index.tree.process)
      .first { index.isWorking($0) || restless.contains($0.pid) }
    if let working, let text = connection(by: Peers(pids: [working.pid]), in: index) {
      obstacles.append(.connected(text, isWorking: true))
    }
    let isUnreadable = index.isUnreadable(candidate)
    if index.sockets == nil || isUnreadable { obstacles.append(.connectionsUnknown) }
    if index.stillness == nil { obstacles.append(.keepingAwakeUnknown) }

    // That the time does not run while somebody uses it goes without saying.
    let isInUse =
      candidate.mayBeInUse || !candidate.state.isEmpty || !one.company.outsiders.isEmpty
      || working != nil || isUnreadable
    if !isInUse, one.length < candidate.needed {
      obstacles.append(
        one.quiet?.isNeverStill(at: clock) == true
          ? .neverStill : .quiet(for: one.length, of: candidate.needed))
    }
    if clock.sinceGap < Self.afterGap {
      obstacles.append(.newlyWatched(for: clock.sinceGap, afterSleep: clock.isAfterSleep))
    }
    // What it is speaks against offering it to a person too, and is told already.
    if let objection = offer.objection(to: candidate),
      objection != .notOffered || candidate.standing.isEmpty
    {
      obstacles.append(objection)
    }
    return obstacles
  }

  /// Why something has to wait for others: one that does not end now has started it, or is
  /// connected with it.
  private func tie(
    of one: Watched, besides ending: Set<ProcessRecord.Key>, in index: CandidateIndex
  ) -> Obstacle? {
    if let starter = one.company.starters.first(where: { !ending.contains($0.key) }) {
      return index.starter(starter)
    }
    let left = one.company.partners.compactMap(index.tree.process)
      .filter { !ending.contains($0.key) }
    return connection(by: Peers(pids: Set(left.map(\.pid))), in: index)
      .map { .connected($0, isWorking: false) }
  }

  private func connection(by peers: Peers, in index: CandidateIndex) -> String? {
    peers.connection(in: index.tree, startsSentence: true, naming: index.name)
  }
}

/// What the app offers a person at one look.
private struct Offer {
  let offered: Set<ProcessRecord.Key>
  let thresholds: StaleThresholds
  let index: CandidateIndex

  /// Why the app would not offer a candidate to a person. Nil when it does.
  func objection(to candidate: CleanupCandidate) -> AutomaticCleanup.Obstacle? {
    guard let first = candidate.members.first(where: { !offered.contains($0.key) })
    else { return nil }
    let isServer = candidate.rule == .idleDevServers || index.kind(of: first) == .devServer
    if isServer, index.isKnownByFolder(first), let project = candidate.finding.project,
      let use = use(of: project)
    {
      return use
    }
    let threshold = isServer ? thresholds.idleDevServer : thresholds.orphan
    if let since = isServer ? candidate.signs.rest : sinceEnd(of: candidate), since < threshold {
      return .belowThreshold(threshold)
    }
    let more = candidate.members.first {
      !offered.contains($0.key) && !candidate.finding.processes.contains($0.key)
    }
    return more.map { .endsMore(name: index.name(of: $0)) } ?? .notOffered
  }

  /// How long ago the Session ended that left a candidate behind.
  private func sinceEnd(of candidate: CleanupCandidate) -> Duration? {
    guard case .orphan(_, let end?) = candidate.finding.reason else { return nil }
    return .seconds(index.now.timeIntervalSince(end))
  }

  /// Which Session of a Project may use what runs in there. Nil when none has worked lately.
  private func use(of project: Project) -> AutomaticCleanup.Obstacle? {
    let sessions = index.reading.inventory.projects.first { $0.project == project }?.sessions ?? []
    if sessions.contains(where: { $0.session.state == .working }) {
      return .projectInUse(name: project.name, workedAgo: nil)
    }
    let ends = index.memory.sessions.values.lazy.filter { $0.project == project }
      .compactMap(\.endedAt)
    let work = sessions.compactMap(\.session.lastActivityAt) + ends
    guard let last = work.max() else { return nil }
    let time = Duration.seconds(index.now.timeIntervalSince(last))
    return time < thresholds.quietProject
      ? .projectInUse(name: project.name, workedAgo: time) : nil
  }
}
