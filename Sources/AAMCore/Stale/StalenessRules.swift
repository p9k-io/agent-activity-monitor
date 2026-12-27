import Foundation

/// Decides what in a Reading is Stale.
///
/// A rule fires only on facts: a state the Harness reported, a time something was observed. What
/// is not known is not judged.
public struct StalenessRules: Sendable {
  public var thresholds: StaleThresholds

  public init(thresholds: StaleThresholds = StaleThresholds()) {
    self.thresholds = thresholds
  }

  public func findings(in reading: Reading, memory: Memory, now: Date) -> [StaleFinding] {
    let inventory = reading.inventory
    var pass = Pass(
      thresholds: thresholds, inventory: inventory, memory: memory, now: now, tree: reading.tree)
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
      findings += pass.looseFindings(in: project)
    }
    return findings.sorted {
      ($1.memoryBytes, $0.processes.first?.pid ?? 0)
        < ($0.memoryBytes, $1.processes.first?.pid ?? 0)
    }
  }
}

/// One run of the rules over an Inventory.
private struct Pass {
  let thresholds: StaleThresholds
  let inventory: Inventory
  let memory: Memory
  let now: Date
  let tree: ProcessTree

  /// When the last remembered Session of each Project in the Inventory ended. Thousands are
  /// remembered, so they are gone through once, and only when a Project has to be judged by it.
  lazy var lastEnds: [Project: Date] = {
    let projects = Set(inventory.projects.map(\.project))
    let past = memory.sessions.values.filter { projects.contains($0.project) }
    return Dictionary(
      past.compactMap { session in session.endedAt.map { (session.project, $0) } },
      uniquingKeysWith: max)
  }()

  /// The virtual machines that are judged. Their kind also covers what starts a machine or keeps
  /// it alive, and that says nothing about whether the machine is still needed.
  private static let judgedMachines: Set<String> = [
    "com.apple.Virtualization.VirtualMachine", "vfkit", "qemu-system-aarch64",
  ]
  private static let restingStates: Set<SessionState> = [.idle, .waiting, .background]
  /// How much later a server must have started for an earlier copy to count as left behind.
  private static let restartGap: TimeInterval = 60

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
      project: session.project, session: session.id, group.processes.map(\.process))
  }

  /// Since when a Session has not worked. Nil while it does, and when nobody can tell.
  private func restsSince(_ group: SessionInventory) -> Date? {
    let session = group.session
    guard Self.restingStates.contains(session.state), let active = session.lastActivityAt
    else { return nil }
    guard session.mayShow != nil else { return active }
    // Somebody may have gone on in another conversation there. Then the window did something.
    let window = group.processes.filter { $0.evidence == .tree && !$0.process.isZombie }
    return idleSince(window.map(\.process)).map { max(active, $0) }
  }

  func zombies(in group: SessionInventory) -> [StaleFinding] {
    group.processes.filter(\.process.isZombie).map { zombie in
      finding(
        .ownerlessLeftover, .zombie(parent: zombie.process.parentPID),
        title: zombie.process.name, project: group.session.project, session: group.session.id,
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
          title: newest.name, project: group.session.project, session: group.session.id, older)
      }
  }

  func idleDevServers(in group: SessionInventory) -> [StaleFinding] {
    guard Self.restingStates.contains(group.session.state) else { return [] }
    let members = Set(group.processes.map(\.process.pid))
    return devServerRoots(among: group.processes).compactMap { server in
      idleDevServer(
        server, within: members, project: group.session.project, session: group.session.id)
    }
  }

  // MARK: Loose processes

  mutating func looseFindings(in project: ProjectInventory) -> [StaleFinding] {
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
      guard attributed?.isOrphan == true || !mayHaveSessions || quietSince(project) != nil
      else { continue }
      if let idle = idleDevServer(server, within: members, project: project.project, session: nil) {
        findings.append(idle)
      }
    }

    let orphans = loose.filter { $0.isOrphan && !serverTrees.contains($0.process.pid) }
    for (former, group) in Dictionary(grouping: orphans, by: \.formerSession) {
      let since = former.flatMap { memory.sessions[$0]?.endedAt }
      let youngest = group.map(\.process.startedAt).max() ?? now
      guard hasPassed(thresholds.orphan, since: since ?? youngest) else { continue }
      findings.append(
        finding(
          .ownerlessLeftover, .orphan(formerSession: former, since: since),
          title: "Left behind in \(project.project.name)",
          project: project.project, session: nil, group.map(\.process)))
    }

    let induced = loose.filter {
      !$0.isOrphan && Self.isInduced($0)
        && tree.parent(of: $0.process.pid).map { members.contains($0.pid) } != true
    }
    if !induced.isEmpty, let since = quietSince(project) {
      for root in induced {
        findings.append(
          finding(
            .forgottenInducedLoad, .projectQuiet(since: since),
            title: root.process.name, project: project.project, session: nil,
            subtree(of: root.process, within: members),
            // Ending a virtual machine ends every container in it. It is only shown.
            canCleanUp: root.kind != .virtualMachine))
      }
    }
    return findings
  }

  private static func isInduced(_ attributed: AttributedProcess) -> Bool {
    switch attributed.kind {
    case .simulator, .browserContent: true
    case .virtualMachine: judgedMachines.contains(attributed.process.name)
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
      || attributed.kind == .container && ProcessClassifier.isWatching(attributed.process)
  }

  private func idleDevServer(
    _ server: ProcessRecord, within members: Set<Int32>, project: Project, session: SessionID?
  ) -> StaleFinding? {
    let processes = subtree(of: server, within: members)
    guard let since = idleSince(processes), hasPassed(thresholds.idleDevServer, since: since)
    else { return nil }
    return finding(
      .idleDevServer, .serverIdle(since: since),
      title: server.name, project: project, session: session, processes)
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

  private func hasPassed(_ duration: Duration, since date: Date) -> Bool {
    now.timeIntervalSince(date) >= duration.seconds
  }

  /// The process and what it started, as far as that is among `members`, by identifier.
  private func subtree(of process: ProcessRecord, within members: Set<Int32>) -> [ProcessRecord] {
    ([process] + tree.descendants(of: process.pid).filter { members.contains($0.pid) })
      .sorted { $0.pid < $1.pid }
  }

  private func finding(
    _ kind: StaleFinding.Kind, _ reason: StaleFinding.Reason, title: String, project: Project,
    session: SessionID?, _ processes: [ProcessRecord], canCleanUp: Bool = true
  ) -> StaleFinding {
    StaleFinding(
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
