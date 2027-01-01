import Foundation

/// Decides what in a Reading is Stale.
///
/// A rule fires only on facts: a state the Harness reported, a time something was observed. What
/// is not known is not judged.
public struct StalenessRules: Sendable {
  public var thresholds: StaleThresholds
  private let ownUser: UInt32
  private let catalog: ProgramCatalog

  /// - Parameters:
  ///   - ownUser: Only what this user runs can be ended, so only that is found.
  ///   - catalog: Knows what programs are called, and which of them are idle helpers.
  public init(
    ownUser: UInt32, thresholds: StaleThresholds = StaleThresholds(),
    catalog: ProgramCatalog = .standard
  ) {
    self.ownUser = ownUser
    self.thresholds = thresholds
    self.catalog = catalog
  }

  /// - Parameter launch: What launchd runs. Nil when it has given no answer.
  public func findings(
    in reading: Reading, memory: Memory, launch: LaunchState?, now: Date
  ) -> [StaleFinding] {
    judge(reading, memory: memory, launch: launch, now: now).findings
  }

  /// What is Stale, and whether there may be more of it: something that looks like it and started
  /// after launchd was asked may be a background item, so it takes a younger answer to tell.
  public func judge(
    _ reading: Reading, memory: Memory, launch: LaunchState?, now: Date
  ) -> (findings: [StaleFinding], needsYoungerLaunchState: Bool) {
    let inventory = reading.inventory
    var pass = pass(over: reading, memory: memory, launch: launch, now: now)
    var findings: [StaleFinding] = []
    for project in inventory.projects {
      for group in project.sessions {
        if let idle = pass.idleSession(group) {
          // Cleaning up the Session covers everything inside it.
          findings.append(idle)
        } else {
          findings += pass.zombies(in: group)
          findings += pass.olderDuplicates(in: group)
          findings += pass.idleDevServers(in: group)
        }
      }
      findings += pass.looseFindings(in: project, includeInducedLoad: true)
    }
    findings += pass.idleHelpers(besides: findings)
    return (Self.sorted(findings), pass.needsYoungerLaunchState)
  }

  /// What the Cleanup rules that are on have to watch, so that they can tell how long it has done
  /// nothing.
  ///
  /// A rule measures the time itself, from the first quiet moment. So nothing here waits for a
  /// threshold, and a server that only its folder is known by does not wait until its Project is
  /// quiet: every message there would begin its time anew. Whether something may go, what is told
  /// a person decides, and that waits for all of this. Of a live Session there is only what a
  /// person is told about, because a rule never ends that and only says why.
  public func candidates(
    for rules: Set<CleanupRule>, in reading: Reading, memory: Memory, launch: LaunchState?,
    now: Date
  ) -> (findings: [StaleFinding], needsYoungerLaunchState: Bool) {
    guard !rules.isEmpty else { return ([], false) }
    var pass = pass(over: reading, memory: memory, launch: launch, now: now)
    var early = pass
    early.thresholds.orphan = .zero
    early.thresholds.idleDevServer = .zero
    early.waitsForProject = false
    var found: [StaleFinding] = []
    for project in reading.inventory.projects {
      for group in project.sessions where pass.idleSession(group) == nil {
        found += pass.idleDevServers(in: group)
      }
      found += early.looseFindings(in: project, includeInducedLoad: false)
    }
    return (
      Self.sorted(found.filter { CleanupRule(for: $0).map(rules.contains) == true }),
      early.needsYoungerLaunchState
    )
  }

  private func pass(
    over reading: Reading, memory: Memory, launch: LaunchState?, now: Date
  ) -> Pass {
    Pass(
      ownUser: ownUser, thresholds: thresholds, inventory: reading.inventory, memory: memory,
      now: now, tree: reading.tree, catalog: catalog,
      background: BackgroundWork(tree: reading.tree, launch: launch))
  }

  /// What holds most memory comes first.
  private static func sorted(_ findings: [StaleFinding]) -> [StaleFinding] {
    findings.sorted {
      ($1.memoryBytes, $0.processes.first?.pid ?? 0)
        < ($0.memoryBytes, $1.processes.first?.pid ?? 0)
    }
  }
}

/// One run of the rules over an Inventory.
private struct Pass {
  let ownUser: UInt32
  var thresholds: StaleThresholds
  let inventory: Inventory
  let memory: Memory
  let now: Date
  let tree: ProcessTree
  let catalog: ProgramCatalog
  let background: BackgroundWork
  /// Whether a server that only its folder is known by is in use for as long as somebody works in
  /// its Project.
  var waitsForProject = true

  /// Whether something was left out only because launchd may run it.
  private(set) var needsYoungerLaunchState = false

  /// When the last remembered Session of each Project in the Inventory ended. Thousands are
  /// remembered, so they are gone through once, and only when a Project has to be judged by it.
  lazy var lastEnds: [Project: Date] = {
    let projects = Set(inventory.projects.map(\.project))
    let past = memory.sessions.values.filter { projects.contains($0.project) }
    return Dictionary(
      past.compactMap { session in session.endedAt.map { (session.project, $0) } },
      uniquingKeysWith: max)
  }()

  private static let restingStates: Set<SessionState> = [.idle, .waiting, .background]
  /// How much later a server must have started for an earlier copy to count as left behind.
  private static let restartGap: TimeInterval = 60
  /// How long a helper must have done nothing. The next command takes a little longer without it,
  /// and nothing else is lost, so there is no need to wait for hours.
  private static let idleHelper: Duration = .seconds(600)

  // MARK: Sessions

  /// Nil as well for a Session without a window: there is nothing to end as a whole.
  func idleSession(_ group: SessionInventory) -> StaleFinding? {
    let session = group.session
    guard session.ownsRoot, let since = restsSince(group),
      hasPassed(thresholds.idleSession, since: since)
    else { return nil }
    return finding(
      .idleSession, .sessionIdle(since: since),
      title: session.title ?? session.project.name,
      project: session.project, session: session.id, group.endingWithIt.map(\.process))
  }

  /// Since when a Session has not worked. Nil while it does, and when nobody can tell.
  private func restsSince(_ group: SessionInventory) -> Date? {
    let session = group.session
    guard Self.restingStates.contains(session.state), let active = session.lastActivityAt
    else { return nil }
    guard session.mayShow != nil else { return active }
    // Somebody may have gone on in another conversation there. Then the window did something. A
    // server it has for itself keeps up with what those of all others write, so what that does says
    // nothing about it.
    let window = group.processes.filter {
      $0.evidence == .tree && !$0.process.isZombie
        && !catalog.isOwnServer($0.process, of: session.id.harness)
    }
    return idleSince(window.map(\.process)).map { max(active, $0) }
  }

  func zombies(in group: SessionInventory) -> [StaleFinding] {
    group.processes.filter(\.process.isZombie).compactMap { zombie in
      finding(
        .ownerlessLeftover, .zombie(parent: zombie.process.parentPID),
        title: name(of: zombie.process), project: group.session.project, session: group.session.id,
        [zombie.process], canCleanUp: false)
    }
  }

  /// An MCP server that was started again leaves its earlier copies running.
  func olderDuplicates(in group: SessionInventory) -> [StaleFinding] {
    let servers = group.processes.filter { $0.kind == .mcpServer && !$0.process.isZombie }
    let members = Set(group.processes.map(\.process.pid))
    return Dictionary(grouping: servers.map(\.process), by: Signature.init)
      .values
      .compactMap { copies -> StaleFinding? in
        let ordered = copies.sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
        guard let newest = ordered.last else { return nil }
        // Copies started together are separate servers. A copy left behind is older.
        let leftBehind = ordered.filter {
          newest.startedAt.timeIntervalSince($0.startedAt) > Self.restartGap
        }
        guard !leftBehind.isEmpty else { return nil }
        let older = leftBehind.flatMap { subtree(of: $0, within: members) }
        return finding(
          .ownerlessLeftover, .olderDuplicate(of: newest.pid),
          title: name(of: newest), project: group.session.project, session: group.session.id, older)
      }
  }

  mutating func idleDevServers(in group: SessionInventory) -> [StaleFinding] {
    guard Self.restingStates.contains(group.session.state) else { return [] }
    let members = Set(group.processes.map(\.process.pid))
    var findings: [StaleFinding] = []
    for server in devServerRoots(among: group.processes) {
      let idle = idleDevServer(
        server, within: members, project: group.session.project, session: group.session.id)
      if let idle, isNobodysItem(server) { findings.append(idle) }
    }
    return findings
  }

  // MARK: Loose processes

  mutating func looseFindings(
    in project: ProjectInventory, includeInducedLoad: Bool
  ) -> [StaleFinding] {
    // What may belong to a Session that lives is neither found nor ended with what is.
    let loose = project.loose.filter { !$0.isOwnerUnknown }
    let members = Set(loose.map(\.process.pid))
    /// Whether a Session may be there that uses what others have started.
    let mayHaveSessions = !project.sessions.isEmpty || loose.count < project.loose.count
    let servers = devServerRoots(among: loose)
    let serverTrees = Set(servers.flatMap { subtree(of: $0, within: members).map(\.pid) })

    var findings: [StaleFinding] = []
    // A dev server is judged by whether anything still uses it, Orphan or not.
    for server in servers {
      let attributed = loose.first { $0.process.pid == server.pid }
      guard
        attributed?.isOrphan == true || !mayHaveSessions || !waitsForProject
          || quietSince(project) != nil
      else { continue }
      let idle = idleDevServer(server, within: members, project: project.project, session: nil)
      if let idle, isNobodysItem(server) { findings.append(idle) }
    }

    let orphans = loose.filter { $0.isOrphan && !serverTrees.contains($0.process.pid) }
    for (former, group) in Dictionary(grouping: orphans, by: \.formerSession) {
      let since = former.flatMap { memory.sessions[$0]?.endedAt }
      let youngest = group.map(\.process.startedAt).max() ?? now
      guard hasPassed(thresholds.orphan, since: since ?? youngest) else { continue }
      findings += leftovers(
        group.map(\.process), in: project.project,
        because: .orphan(formerSession: former, since: since))
    }

    // Only the manual review needs the Project's last Session end for induced load.
    guard includeInducedLoad else { return findings }
    let induced = loose.filter {
      !$0.isOrphan && Self.isInduced($0)
        && tree.parent(of: $0.process.pid).map { members.contains($0.pid) } != true
    }
    if !induced.isEmpty, let since = quietSince(project) {
      findings += induced.compactMap { root in
        finding(
          .forgottenInducedLoad, .projectQuiet(since: since),
          title: name(of: root.process), project: project.project, session: nil,
          subtree(of: root.process, within: members))
      }
    }
    return findings
  }

  /// What one Session left behind, one finding for each program. Whatever else goes on working
  /// then does not stand in the way of those that do nothing.
  private mutating func leftovers(
    _ orphans: [ProcessRecord], in project: Project, because reason: StaleFinding.Reason
  ) -> [StaleFinding] {
    let members = Set(orphans.map(\.pid))
    var programs: [String: [ProcessRecord]] = [:]
    for process in orphans where !process.isZombie {
      // What an Orphan has started goes with it.
      if let parent = tree.parent(of: process.pid), members.contains(parent.pid) { continue }
      guard isNobodysItem(process) else { continue }
      programs[catalog.program(of: process).name, default: []].append(process)
    }
    return programs.compactMap { name, tops in
      finding(
        .ownerlessLeftover, reason, title: name, project: project, session: nil,
        tops.flatMap { connected(to: $0, within: members) }.sorted { $0.pid < $1.pid })
    }
  }

  /// The process and what it started, down to whatever is not among `members`. What hangs below
  /// that is a finding of its own, and nothing may be in two of them.
  private func connected(
    to process: ProcessRecord, within members: Set<Int32>
  ) -> [ProcessRecord] {
    let children = tree.children(of: process.pid).filter { members.contains($0.pid) }
    return [process] + children.flatMap { connected(to: $0, within: members) }
  }

  /// Whether launchd has nothing to do with something that looks like nobody needs it. It is
  /// asked last, because when nobody can tell yet, somebody has to ask launchd again.
  private mutating func isNobodysItem(_ process: ProcessRecord) -> Bool {
    let answer = background.isPartOfItem(process)
    if answer == .notYet { needsYoungerLaunchState = true }
    return answer == .no
  }

  private static func isInduced(_ attributed: AttributedProcess) -> Bool {
    switch attributed.kind {
    case .simulator, .browserContent: true
    // What starts a machine or keeps it alive says nothing about whether the machine is needed.
    case .virtualMachine: !ProcessClassifier.keepsMachine(attributed.process)
    // Nobody can tell from here who uses a container or a database, so they are not offered.
    case .container, .database, .buildServer: false
    case .harness, .mcpServer, .devServer, .languageServer, .testRunner, .other: false
    }
  }

  /// Since when nothing in the Project has worked, once that is long enough to call it quiet. Nil
  /// as well when something works now, when the time is not known, and when a process there may be
  /// of a Session nobody can tell anything about.
  private mutating func quietSince(_ project: ProjectInventory) -> Date? {
    guard !project.loose.contains(where: \.isOwnerUnknown) else { return nil }
    var rests: [Date] = []
    for session in project.sessions {
      guard let active = restsSince(session), hasPassed(thresholds.quietProject, since: active)
      else { return nil }
      rests.append(active)
    }
    // Asked last, because finding it out takes longer than everything else.
    if let ended = lastEnds[project.project] {
      guard hasPassed(thresholds.quietProject, since: ended) else { return nil }
      rests.append(ended)
    }
    return rests.max()
  }

  // MARK: Dev servers

  /// Dev servers that are not started by another dev server among `processes`.
  private func devServerRoots(among processes: [AttributedProcess]) -> [ProcessRecord] {
    let servers = Set(processes.filter(Self.isServer).map(\.process.pid))
    return processes.map(\.process).filter { process in
      servers.contains(process.pid)
        && !tree.ancestors(of: process.pid).contains { servers.contains($0.pid) }
    }
  }

  /// Whether it waits as a dev server does. `docker compose up --watch` does so too, although its
  /// kind says something else about it.
  private static func isServer(_ attributed: AttributedProcess) -> Bool {
    attributed.kind == .devServer
      || attributed.kind == .container
        && ProcessClassifier.isWatchingForContainers(attributed.process)
  }

  private func idleDevServer(
    _ server: ProcessRecord, within members: Set<Int32>, project: Project, session: SessionID?
  ) -> StaleFinding? {
    let processes = subtree(of: server, within: members)
    guard let since = idleSince(processes), hasPassed(thresholds.idleDevServer, since: since)
    else { return nil }
    return finding(
      .idleDevServer, .serverIdle(since: since),
      title: name(of: server), project: project, session: session, processes)
  }

  // MARK: Helpers of developers

  /// Helpers that wait for the next command. They go on when what started them has ended, so what
  /// still hangs below something else is in use there.
  ///
  /// - Parameter found: What is Stale already for another reason.
  mutating func idleHelpers(besides found: [StaleFinding]) -> [StaleFinding] {
    let found = Set(found.flatMap(\.processes))
    /// Those that nobody known has started, with the Project they run in.
    var free: [Int32: Project?] = [:]
    for process in inventory.unattributed { free[process.pid] = .some(nil) }
    for project in inventory.projects {
      for attributed in project.loose where !attributed.isOwnerUnknown {
        free[attributed.process.pid] = project.project
      }
    }

    var findings: [StaleFinding] = []
    for process in inventory.unattributed + inventory.projects.flatMap({ $0.loose.map(\.process) })
    where process.parentPID == 1 {
      let program = catalog.program(of: process)
      guard ProgramCatalog.idleHelpers.contains(program.name), let project = free[process.pid],
        let startsAgain = catalog.note(on: process)?.startsAgain
      else { continue }
      let processes = ([process] + tree.descendants(of: process.pid)).sorted { $0.pid < $1.pid }
      guard processes.allSatisfy({ free[$0.pid] != nil && !found.contains($0.key) }),
        let since = idleSince(processes.filter { !$0.isZombie }),
        hasPassed(Self.idleHelper, since: since), isNobodysItem(process)
      else { continue }
      findings += [
        finding(
          .idleHelper, .helperIdle(since: since, startsAgain: startsAgain), title: program.name,
          project: project, session: nil, processes)
      ].compactMap(\.self)
    }
    return findings
  }

  /// Since when none of the processes has done anything. Nil when one of them works, or when
  /// nobody watches it and so nobody can tell.
  private func idleSince(_ processes: [ProcessRecord]) -> Date? {
    var latest: Date?
    for process in processes {
      guard case .idle(let since, _) = memory.idleTime(of: process.key, now: now) else {
        return nil
      }
      latest = max(latest ?? since, since)
    }
    return latest
  }

  // MARK: Helpers

  /// What a person calls the program. Its file often says no more than what runs it: `node` is
  /// `vite` to them, and to somebody else a server of their own.
  private func name(of process: ProcessRecord) -> String { catalog.program(of: process).name }

  private func hasPassed(_ duration: Duration, since date: Date) -> Bool {
    now.timeIntervalSince(date) >= duration.seconds
  }

  /// The process and what it started, as far as that is among `members`, by identifier.
  private func subtree(of process: ProcessRecord, within members: Set<Int32>) -> [ProcessRecord] {
    ([process] + tree.descendants(of: process.pid).filter { members.contains($0.pid) })
      .sorted { $0.pid < $1.pid }
  }

  /// Nil when nothing of it can be ended. What others run goes on whatever becomes of the rest, and
  /// what has ended is only listed until somebody collects it. So neither is part of what a person
  /// is told to clean up.
  private func finding(
    _ kind: StaleFinding.Kind, _ reason: StaleFinding.Reason, title: String, project: Project?,
    session: SessionID?, _ processes: [ProcessRecord], canCleanUp: Bool = true
  ) -> StaleFinding? {
    let processes =
      canCleanUp ? processes.filter { $0.userID == ownUser && !$0.isZombie } : processes
    guard !processes.isEmpty else { return nil }
    return StaleFinding(
      kind: kind, reason: reason, title: title, project: project, session: session,
      processes: processes.map(\.key),
      memoryBytes: processes.reduce(0) { $0 + $1.memoryBytes },
      canCleanUp: canCleanUp)
  }
}

/// What makes two processes copies of the same server.
private struct Signature: Hashable {
  let parent: Int32
  let path: String
  let arguments: [String]

  init(_ process: ProcessRecord) {
    parent = process.parentPID
    path = process.executablePath
    arguments = process.arguments
  }
}
