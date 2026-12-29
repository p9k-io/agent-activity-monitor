import Foundation

/// What one look found, arranged so that questions about one process are quick to answer.
///
/// There are more than a thousand processes to ask about. What their answers share is worked out
/// once, and only when one of them needs it.
final class LookIndex {
  /// Where the Attribution has put a process.
  struct Place {
    let attributed: AttributedProcess
    let belonging: Belonging
    /// The live Session it belongs to.
    var session: Session?
    /// The engine that runs it for nobody in particular.
    var engine: Engine?
  }

  /// Who is connected to some processes, or needs them at the other end of a pipe, and does not end
  /// with them.
  struct Clients {
    let known: Peers
    /// Whether there cannot be more of them than those that are known.
    let isComplete: Bool
  }

  let reading: Reading
  let memory: Memory
  let facts: MachineFacts
  let planner: CleanupPlanner
  let now: Date
  let names: ProcessNames
  let background: BackgroundWork
  let kept: KeptProcesses

  private let places: [Int32: Place]
  private let resolver: any ProjectResolver
  private let folders: ProjectPlaces

  init(
    reading: Reading, memory: Memory, facts: MachineFacts, planner: CleanupPlanner, now: Date,
    catalog: ProgramCatalog, projects: any ProjectResolver, places: ProjectPlaces
  ) {
    self.reading = reading
    self.memory = memory
    self.facts = facts
    var configured = planner
    configured.catalog = catalog
    self.planner = configured
    self.now = now
    resolver = projects
    folders = places
    names = ProcessNames(inducedLoad: facts.inducedLoad, catalog: catalog)
    background = BackgroundWork(tree: reading.tree, launch: facts.launch)
    kept = KeptProcesses(facts.kept, in: reading.tree)
    self.places = Self.places(in: reading.inventory)
    folders.keep(only: reading.snapshot.processes)
  }

  static func places(in inventory: Inventory) -> [Int32: Place] {
    var places: [Int32: Place] = [:]
    for project in inventory.projects {
      for group in project.sessions {
        let session = group.session
        let belonging = Belonging.session(
          session.id, title: session.displayTitle, project: session.project)
        for attributed in group.processes {
          places[attributed.process.pid] = Place(
            attributed: attributed, belonging: belonging, session: session)
        }
      }
      for attributed in project.loose {
        places[attributed.process.pid] = Place(
          attributed: attributed, belonging: .project(project.project))
      }
    }
    for group in inventory.engines {
      for attributed in group.processes {
        places[attributed.process.pid] = Place(
          attributed: attributed, belonging: .engine(group.engine.harness), engine: group.engine)
      }
    }
    return places
  }

  var tree: ProcessTree { reading.tree }

  // MARK: One process

  func place(of process: ProcessRecord) -> Place? { places[process.pid] }

  /// The process with this identity. Nil when it is gone, also when another one has its number.
  func running(_ key: ProcessRecord.Key) -> ProcessRecord? {
    tree.process(key.pid).flatMap { $0.key == key ? $0 : nil }
  }

  private lazy var loadByHolder = Dictionary(
    facts.inducedLoad.compactMap { load in load.holder.map { ($0, load) } },
    uniquingKeysWith: { first, _ in first })

  /// The load that ends with a process: what the process is a part of, or what it holds.
  func load(heldBy process: ProcessRecord) -> InducedLoad? {
    names.load(of: process) ?? loadByHolder[process.key]
  }

  func kind(of process: ProcessRecord) -> ProcessKind {
    places[process.pid]?.attributed.kind ?? names.catalog.facts(about: process).kind
  }

  /// Whether macOS runs a process in the background and starts it again when it needs it.
  func isService(_ process: ProcessRecord) -> Bool {
    SystemPlaces.isService(process, in: tree, launch: facts.launch, catalog: names.catalog)
  }

  /// Whether the file a process runs belongs to a Project. Its path tells when it lies in there.
  /// A worktree lies somewhere else and belongs to it as well, and that only the disk tells.
  func isPart(_ path: String, of project: Project, for process: ProcessRecord) -> Bool {
    if SystemPlaces.lies(path, in: project.root) { return true }
    guard let slash = path.lastIndex(of: "/"), slash != path.startIndex else { return false }
    return folders.project(of: String(path[..<slash]), for: process, asking: resolver) == project
  }

  // MARK: Several processes

  /// What processes that would end together did lately, as far as it speaks against that.
  func work(of processes: [ProcessRecord]) -> RecentWork {
    RecentWork(
      workers(among: processes).lazy.map { self.memory.idleTime(of: $0.key, now: self.now) },
      now: now)
  }

  /// Of processes that would end together, those whose work speaks against it.
  ///
  /// A window can have a server of its own. That keeps up with what the servers of all other
  /// windows write, so it does something whenever somebody works in one of those. Whether it works
  /// for its own Session, the state of that tells, and nobody else misses it once its window is
  /// gone.
  func workers(among processes: [ProcessRecord]) -> [ProcessRecord] {
    guard processes.count > 1 else { return processes }
    return processes.filter { process in
      guard let session = places[process.pid]?.session, Self.restingStates.contains(session.state),
        isOwnServer(process, of: session)
      else { return true }
      return !tree.ancestors(of: process.pid).contains { above in
        session.windows.contains(above.key) && processes.contains { $0.key == above.key }
      }
    }
  }

  /// In these a Session is known not to work.
  private static let restingStates: Set<SessionState> = [.idle, .waiting, .background]

  /// Whether a process is the server that a window of a Session has for itself.
  func isOwnServer(_ process: ProcessRecord, of session: Session) -> Bool {
    places[process.pid]?.attributed.evidence == .tree
      && names.catalog.isOwnServer(process, of: session.id.harness)
  }

  /// What some processes that would end have started and somebody else runs. It goes on without
  /// them, and nobody watches whether it still works. Nil when there is none.
  func foreign(below processes: [ProcessRecord]) -> ProcessRecord? {
    let ending = Set(processes.map(\.pid))
    let started = processes.flatMap { tree.children(of: $0.pid) }.filter {
      $0.userID != planner.ownUser && !ending.contains($0.pid)
    }
    let all = started.flatMap { [$0] + tree.descendants(of: $0.pid) }.filter {
      $0.userID != planner.ownUser && !$0.isZombie
    }
    // It only runs something for somebody else.
    return all.first { $0.name != "sudo" } ?? all.first
  }

  /// What a process of somebody else does in the middle of what a person runs: "restic runs in it
  /// as root".
  func presence(of foreign: ProcessRecord) -> String {
    "\(names.program(of: foreign).name) runs in it as "
      + (foreign.userID == 0 ? "root" : "another user")
  }

  /// Who is at the other end of the pipes of each process that was asked about.
  var partnersByPID: [Int32: Peers] = [:]

  func clients(of pids: Set<Int32>) -> Clients {
    guard let sockets = facts.sockets else { return Clients(known: Peers(), isComplete: false) }
    var known = sockets.clients(of: pids)
    let partners = partners(of: pids, in: sockets)
    known.pids.formUnion(partners.pids)
    known.unknown += partners.unknown
    return Clients(known: known, isComplete: sockets.unreadable.isDisjoint(with: pids))
  }

  /// Who is connected to something, each program once: "Example Browser is connected to it". Nil
  /// when it is nobody.
  ///
  /// - Parameter startsSentence: Whether nothing comes before it. The name of a program is
  ///   written as it is all the same.
  func connection(by clients: Peers, startsSentence: Bool = false) -> String? {
    clients.connection(in: tree, startsSentence: startsSentence) { names.program(of: $0).name }
  }

  // MARK: Sessions

  /// Every live Session with what is attributed to it.
  private(set) lazy var groups = reading.inventory.projects.flatMap(\.sessions)
  private lazy var sessions = groups.map(\.session)

  func session(_ id: SessionID) -> Session? { sessions.first { $0.id == id } }

  private(set) lazy var iTermServers = Self.iTermServers(in: tree, catalog: names.catalog)

  /// The Sessions with a window that runs in a process. Most processes have none, so each is counted
  /// from its windows upwards. A window that has ended already ends with nothing.
  private lazy var sessionsBelow: [Int32: [Session]] = {
    var below: [Int32: [Session]] = [:]
    for session in sessions {
      let windows = session.windows.filter { running($0)?.isZombie == false }
      let around = windows.flatMap { surroundings(of: $0.pid).map(\.pid) }
      for pid in Set(around) { below[pid, default: []].append(session) }
    }
    return below
  }()

  /// The other Sessions that end when a process does, because a window of theirs runs in it.
  func sessions(below process: ProcessRecord) -> [Session] {
    let own = places[process.pid]?.session?.id
    return (sessionsBelow[process.pid] ?? []).filter { $0.id != own }
  }

  /// The Sessions with a window among some processes or below one of them, whether what is in
  /// between may be ended or not.
  func sessions(withWindowIn processes: [ProcessRecord]) -> [Session] {
    processes.flatMap { process in
      let own = places[process.pid]?.session
      return (own?.windows.contains(process.key) == true ? [own].compactMap(\.self) : [])
        + (sessionsBelow[process.pid] ?? [])
    }
  }

  /// The Sessions that end when an engine does: those whose work it does, and those with a window
  /// of their own in it, as when somebody has started another Harness there.
  func sessions(in engine: Engine) -> [Session] {
    let inside = Set((sessionsBelow[engine.root.pid] ?? []).map(\.id))
    return sessions.filter { $0.engines.contains(engine.root) || inside.contains($0.id) }
  }

  // MARK: Ports

  /// The ports each process waits for connections on.
  private(set) lazy var ports: [Int32: [PortUse]] = {
    var ports: [Int32: [PortUse]] = [:]
    for listener in facts.sockets?.listeners ?? [] {
      guard let process = tree.process(listener.pid),
        !facts.unconfirmedListeners.contains(listener.pid)
      else { continue }
      ports[listener.pid, default: []].append(
        PortUse(
          process: process, port: listener.port, reach: listener.reach,
          clients: facts.sockets?.clients(of: listener)))
    }
    for listener in facts.foreign ?? [] {
      guard let process = tree.process(listener.pid), listener.matches(process.key) else {
        continue
      }
      ports[listener.pid, default: []].append(
        PortUse(process: process, port: listener.port, reach: listener.reach, clients: nil))
    }
    return ports
  }()
}

extension Peers {
  /// Who of them is connected to something, each program once: "Example Browser is connected to it".
  /// Nil when it is nobody.
  ///
  /// - Parameters:
  ///   - startsSentence: Whether nothing comes before it. The name of a program is written as it is
  ///     all the same.
  ///   - name: What the program of a process is called.
  func connection(
    in tree: ProcessTree, startsSentence: Bool = false, naming name: (ProcessRecord) -> String
  ) -> String? {
    guard !isEmpty else { return nil }
    var parties: [String] = []
    for client in pids.sorted().compactMap(tree.process) {
      let name = name(client)
      if !parties.contains(name) { parties.append(name) }
    }
    let isNamed = !parties.isEmpty
    if unknown > 0 || pids.contains(where: { tree.process($0) == nil }) {
      parties.append("something on this Mac")
    }
    if outsideThisMac > 0 { parties.append("something outside this Mac") }
    guard let first = parties.first else { return nil }
    let text =
      switch parties.count {
      case 1: "\(first) is connected to it"
      case 2: "\(first) and \(parties[1]) are connected to it"
      default: "\(first) and \(parties.count - 1) others are connected to it"
      }
    return startsSentence && !isNamed ? text.prefix(1).uppercased() + text.dropFirst() : text
  }
}
