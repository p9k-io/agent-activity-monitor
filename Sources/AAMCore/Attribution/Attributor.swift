import Foundation

/// Sorts the processes of a snapshot into Projects, Sessions and engines.
///
/// Evidence is tried from the strongest: the Session tree, the Session's marker, what Memory
/// holds, and last the working directory of a daemon. A process without Evidence stays
/// unattributed. The Attributor never guesses: a process that may belong to a Session that lives
/// is not called one that was left behind.
///
/// An application a person installed goes by the tree alone. A Session may have opened it, and
/// then it carries the Session's marker for as long as it runs, but it is there for everybody.
public struct Attributor: Sendable {
  private let projects: any ProjectResolver
  private let home: String?

  /// - Parameters:
  ///   - projects: Decides the Project of a marked process whose Session nobody saw.
  ///   - home: The person's home directory. Nothing is inferred into it or into what is above
  ///     it, however a Session came to work there.
  public init(
    projects: any ProjectResolver = DirectoryAsProject(),
    home: String? = nil
  ) {
    self.projects = projects
    self.home = home
  }

  /// - Parameters:
  ///   - tree: That of the snapshot, with the engines cut off, from whoever has built it. Without
  ///     it, one is built.
  ///   - memory: What earlier looks found.
  ///   - index: The index of `memory`, from whoever keeps one. Without it, one is built.
  ///   - unknownMarkers: Those of which nobody can tell whose they are.
  ///   - catalog: Quicker to ask for the kinds of the processes it has learned.
  public func inventory(
    of snapshot: Snapshot,
    in tree: ProcessTree? = nil,
    sessions: [Session],
    engines: [Engine] = [],
    memory: Memory = .empty,
    index: AttributionIndex? = nil,
    unknownMarkers: [String: Set<String>] = [:],
    catalog: ProgramCatalog = .standard
  ) -> Inventory {
    let tree =
      tree ?? ProcessTree(snapshot.processes, engines: Set(engines.map(\.root.pid)))
    // A Session whose root is gone, or whose identifier now belongs to another process, is over.
    let live = sessions.filter { tree.process($0.root.pid)?.key == $0.root }
    var sorter = Sorter(
      live: live, engines: engines, memory: memory,
      index: index ?? AttributionIndex(memory: memory), unknown: unknownMarkers, tree: tree,
      catalog: catalog, home: home)

    var pending: [ProcessRecord] = []
    for process in snapshot.processes where !sorter.attribute(process, projects: projects) {
      pending.append(process)
    }
    // What a loose process started belongs where the loose process belongs.
    let unattributed = pending.filter { !sorter.inherit($0) }

    return Inventory(
      takenAt: snapshot.takenAt,
      projects: sorter.projectInventories(),
      engines: sorter.engineInventories(),
      unattributed: unattributed
    )
  }
}

/// The Project of a directory is the directory itself. Used where no resolver is given.
public struct DirectoryAsProject: ProjectResolver {
  public init() {}

  public func project(for directory: String) -> Project {
    Project(root: directory)
  }
}

/// The working state of one attribution pass.
private struct Sorter {
  /// What everything below a process belongs to, as far as no other one is nearer.
  private enum Root {
    case window(SessionID)
    /// Something an engine runs for a Session.
    case branch(SessionID)
    case engine(ProcessRecord.Key)
  }

  let live: [Session]
  let engines: [Engine]
  let memory: Memory
  let tree: ProcessTree
  let catalog: ProgramCatalog
  let home: String?

  private let liveByID: [SessionID: Session]
  private let roots: [Int32: Root]
  private let engineRoots: [ProcessRecord]
  private let liveByMarker: [Marker: SessionID]
  /// The same by the value alone, which is how a Session is found by its identifier.
  private let liveByValue: [String: SessionID]
  /// Markers of which nobody can tell whose they are.
  private let unknown: [String: Set<String>]
  /// Earlier identifiers of live Sessions. A Session whose root process reports another
  /// identifier than before, as after starting over, is still the same Session.
  private let renamed: [SessionID: SessionID]
  /// What is remembered, and the Projects of the live Sessions.
  private let index: AttributionIndex

  private var owned: [SessionID: [AttributedProcess]] = [:]
  private var ownerByPID: [Int32: (session: SessionID, evidence: Evidence)] = [:]
  private var shared: [ProcessRecord.Key: [AttributedProcess]] = [:]
  private var loose: [Project: [AttributedProcess]] = [:]
  private var looseByPID: [Int32: (project: Project, attributed: AttributedProcess)] = [:]
  /// The root above each process looked at so far, or the process itself; nil inside means none.
  private var rootAbove: [Int32: Root?] = [:]
  /// Whether what a past Session is remembered for may be somebody else's, once that was asked.
  private var doubts: [SessionID: Bool] = [:]

  init(
    live: [Session], engines: [Engine], memory: Memory, index: AttributionIndex,
    unknown: [String: Set<String>], tree: ProcessTree, catalog: ProgramCatalog, home: String?
  ) {
    self.live = live
    self.engines = engines
    engineRoots = engines.compactMap { tree.process($0.root.pid) }
    self.memory = memory
    self.unknown = unknown
    self.tree = tree
    self.catalog = catalog
    self.home = home
    let liveByID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    self.liveByID = liveByID
    // What an engine runs for a Session may be a Session itself, so windows come first.
    roots = Dictionary(
      live.flatMap { session in session.windows.map { ($0.pid, Root.window(session.id)) } }
        + live.flatMap { session in session.branches.map { ($0.pid, Root.branch(session.id)) } }
        + engines.map { ($0.root.pid, Root.engine($0.root)) },
      uniquingKeysWith: { first, _ in first })

    var renamed: [SessionID: SessionID] = [:]
    for session in live {
      for window in session.windows {
        // Two windows of one Session can go on as two. As in Memory, the first takes it all.
        guard let before = memory.lineage[window]?.session, liveByID[before] == nil,
          renamed[before] == nil
        else { continue }
        renamed[before] = session.id
      }
    }
    self.renamed = renamed

    var markers: [Marker: SessionID] = [:]
    var values: [String: SessionID] = [:]
    var index = index
    for session in live {
      for marker in Marker.all(in: session.markers) {
        markers[marker] = session.id
        values[marker.value] = session.id
      }
      index.add(session.project)
    }
    liveByMarker = markers
    liveByValue = values
    self.index = index
  }

  /// Attributes `process` when there is Evidence for it. Returns whether it was attributed.
  mutating func attribute(_ process: ProcessRecord, projects: any ProjectResolver) -> Bool {
    switch root(above: process) {
    case .window(let owner): own(process, by: owner, evidence: .tree)
    case .branch(let owner): own(process, by: owner, evidence: .tagged)
    case .engine(let engine):
      shared[engine, default: []].append(
        AttributedProcess(process: process, evidence: .tree, kind: kind(of: process)))
    case nil: return attributeLoose(process, projects: projects)
    }
    return true
  }

  /// Attributes a process that hangs below no Session and no engine.
  private mutating func attributeLoose(
    _ process: ProcessRecord, projects: any ProjectResolver
  ) -> Bool {
    // What the system started for a tool has nothing on it that would tell whose it is. The tool
    // has, and whatever holds for that holds for both.
    let witness = tree.holder(of: process) ?? process
    let lineage = memory.lineage[witness.key]
    guard lineage != nil || !witness.markers.isEmpty else {
      guard let project = inferredProject(of: witness), !isInApplication(process)
      else { return false }
      place(
        AttributedProcess(process: process, evidence: .inferred, kind: kind(of: process)),
        in: project)
      return true
    }
    guard !isInApplication(process) else { return false }
    /// Where the process runs, whether a Session is known to have worked there or not.
    func surroundings() -> Project? {
      witness.workingDirectory.map { knownProject(containing: $0) ?? projects.project(for: $0) }
    }
    if let owner = liveOwner(marking: witness) {
      own(process, by: owner, evidence: .tagged)
    } else if let lineage, let owner = successor(of: lineage.session) {
      own(process, by: owner, evidence: .remembered)
    } else if isOwnerUnknown(witness, seenIn: lineage?.session) {
      let former = lineage?.project ?? formerOwner(marking: witness)?.project
      guard let project = surroundings() ?? former else { return false }
      place(
        AttributedProcess(
          process: process, evidence: .inferred, kind: kind(of: process), isOwnerUnknown: true),
        in: project)
    } else if let lineage {
      orphan(process, in: lineage.project, evidence: .remembered, from: lineage.session)
    } else if let former = formerOwner(marking: witness) {
      orphan(process, in: former.project, evidence: .tagged, from: former.id)
    } else if !witness.markers.isEmpty, let project = surroundings() {
      // Marked by a Session that ended before anyone looked.
      orphan(process, in: project, evidence: .tagged, from: nil)
    } else {
      return false
    }
    return true
  }

  /// Gives `process` the place of the nearest process above it that has one, if there is one.
  ///
  /// A process manager runs things for everybody who asks. Whoever happened to start it first says
  /// nothing about them, so their place comes from nobody at or above it.
  mutating func inherit(_ process: ProcessRecord) -> Bool {
    // Most of what a Mac runs has nobody above it who has a place.
    let hasHeritage = tree.hasAncestor(of: process.pid) {
      ownerByPID[$0.pid] != nil || looseByPID[$0.pid] != nil
    }
    guard hasHeritage else { return false }
    var isBehindTerminal = process.hasTerminal
    let ancestors = tree.ancestors(of: process.pid)
    for (steps, ancestor) in ancestors.enumerated() {
      let owner = ownerByPID[ancestor.pid]
      let loose = looseByPID[ancestor.pid]
      guard owner != nil || loose != nil else {
        isBehindTerminal = isBehindTerminal || ancestor.hasTerminal
        continue
      }
      guard !isInApplication(process),
        !ancestors[...steps].contains(where: catalog.isProcessManager)
      else { return false }
      if let owner { own(process, by: owner.session, evidence: owner.evidence) }
      guard let found = loose else { return true }
      // An inference reaches only as far as its reasons do: what runs in another directory, on a
      // terminal or below one may be a person's own work, whatever started it.
      if found.attributed.evidence == .inferred {
        let inside =
          process.workingDirectory.map { Self.directory($0, isIn: found.project.root) } ?? true
        guard !isBehindTerminal, inside else { return false }
      }
      place(
        AttributedProcess(
          process: process,
          evidence: found.attributed.evidence,
          kind: kind(of: process),
          isOrphan: found.attributed.isOrphan,
          formerSession: found.attributed.formerSession,
          isOwnerUnknown: found.attributed.isOwnerUnknown),
        in: found.project)
      return true
    }
    return false
  }

  func projectInventories() -> [ProjectInventory] {
    let sessionsByProject = Dictionary(grouping: live, by: \.project)
    let all = Set(sessionsByProject.keys).union(loose.keys)
    return
      all
      // The name is made from the path each time somebody asks, and sorting asks again and again.
      .map { (name: $0.name, project: $0) }
      .sorted { ($0.name, $0.project.root) < ($1.name, $1.project.root) }
      .map { _, project in
        ProjectInventory(
          project: project,
          sessions: (sessionsByProject[project] ?? [])
            .sorted { ($0.root.startedAt, $0.id.value) < ($1.root.startedAt, $1.id.value) }
            .map { session in
              SessionInventory(
                session: session,
                processes: ordered(owned[session.id] ?? [], first: session.root.pid))
            },
          loose: ordered(loose[project] ?? [], first: nil)
        )
      }
  }

  func engineInventories() -> [EngineInventory] {
    engines.filter { shared[$0.root] != nil }.map { engine in
      EngineInventory(
        engine: engine, processes: ordered(shared[engine.root] ?? [], first: engine.root.pid))
    }
  }

  // MARK: Evidence

  /// The root that is the process itself or its nearest ancestor.
  ///
  /// The answer for every process on the way up is kept, so each link of the tree is walked
  /// once per pass however many processes hang below it.
  private mutating func root(above process: ProcessRecord) -> Root? {
    var chain: [Int32] = []
    var found: Root?
    var next: ProcessRecord? = process
    while let pid = next?.pid {
      if let known = rootAbove[pid] {
        found = known
        break
      }
      // A process that is its own ancestor would loop forever.
      guard !chain.contains(pid) else { break }
      chain.append(pid)
      if let root = roots[pid] {
        found = root
        break
      }
      next = tree.parent(of: pid)
    }
    for pid in chain {
      rootAbove[pid] = .some(found)
    }
    return found
  }

  /// Whether the process is part of an application a person installed, or runs because of one.
  private func isInApplication(_ process: ProcessRecord) -> Bool {
    func isOne(_ process: ProcessRecord) -> Bool {
      SystemPlaces.isInstalledApplication(process, home: home, catalog: catalog)
    }
    return isOne(process) || tree.hasAncestor(of: process.pid, where: isOne)
  }

  /// The live Session whose marker the process carries.
  private func liveOwner(marking process: ProcessRecord) -> SessionID? {
    for marker in Marker.all(of: process, besides: engineRoots) {
      if let owner = liveByMarker[marker] { return owner }
      // What an earlier identifier marked belongs to the Session that carries on.
      if let before = index.sessions(with: marker).last(where: { renamed[$0] != nil }) {
        return renamed[before]
      }
      if let owner = index.owner(of: marker, among: { liveByID[$0] != nil }) { return owner }
    }
    return nil
  }

  /// The live Session that carries on for one that was seen earlier: the same one, the one its
  /// root process reports now, or the one that goes by its identifier.
  private func successor(of session: SessionID) -> SessionID? {
    if liveByID[session] != nil { return session }
    return renamed[session] ?? liveByValue[session.value]
  }

  /// Whether nobody can tell whose the process is, so that it may be of a Session that lives.
  ///
  /// - Parameter session: The past Session it was seen in, if there was one.
  private mutating func isOwnerUnknown(
    _ process: ProcessRecord, seenIn session: SessionID?
  ) -> Bool {
    if process.markers.contains(where: { unknown[$0]?.contains($1) == true }) { return true }
    guard let session else { return false }
    if let known = doubts[session] { return known }
    // What it is remembered for may have been for any conversation it claimed.
    let claims = memory.sessions[session]?.markers ?? [:]
    let isInDoubt =
      unknown.values.contains { $0.contains(session.value) }
      || Marker.all(in: claims).contains {
        unknown[$0.name]?.contains($0.value) == true || liveByMarker[$0] != nil
      }
    doubts[session] = isInDoubt
    return isInDoubt
  }

  /// The Session that ended and whose marker the process still carries, with its Project. When
  /// several claimed it, the one that ended last had it longest.
  private func formerOwner(marking process: ProcessRecord) -> (id: SessionID, project: Project)? {
    func end(_ id: SessionID) -> (Date, String) {
      (memory.sessions[id]?.endedAt ?? .distantPast, id.value)
    }
    for marker in Marker.all(of: process, besides: engineRoots) {
      let owners = index.sessions(with: marker).filter { liveByID[$0] == nil }
      if let former = owners.max(by: { end($0) < end($1) }),
        let project = memory.sessions[former]?.project
      {
        return (former, project)
      }
    }
    return nil
  }

  /// A daemon belongs to a known Project when it runs inside it. A process on a terminal, or one
  /// that still has its parent, may be a person's own work and is left alone.
  private func inferredProject(of process: ProcessRecord) -> Project? {
    guard process.parentPID == 1, !process.hasTerminal, let directory = process.workingDirectory
    else { return nil }
    return knownProject(containing: directory)
  }

  /// The innermost Project around a directory that has or had Sessions, unless it is too wide to
  /// infer anything from. Those around it are wider still.
  private func knownProject(containing directory: String) -> Project? {
    index.project(containing: directory).flatMap { isTooWide($0) ? nil : $0 }
  }

  /// The home directory and what is above it hold nearly everything a person runs. A Session that
  /// worked there says nothing about a daemon found there.
  private func isTooWide(_ project: Project) -> Bool {
    home.map { Self.directory($0, isIn: project.root) } ?? false
  }

  private static func directory(_ directory: String, isIn root: String) -> Bool {
    directory == root || directory.hasPrefix(root + "/")
  }

  // MARK: Placement

  private func kind(of process: ProcessRecord) -> ProcessKind {
    switch roots[process.pid] {
    case .window, .engine: .harness
    case .branch, nil: catalog.kind(of: process)
    }
  }

  private mutating func own(_ process: ProcessRecord, by session: SessionID, evidence: Evidence) {
    let isOwnServer = evidence == .tree && catalog.isOwnServer(process, of: session.harness)
    owned[session, default: []].append(
      AttributedProcess(
        process: process, evidence: evidence, kind: isOwnServer ? .harness : kind(of: process)))
    ownerByPID[process.pid] = (session, evidence)
  }

  private mutating func orphan(
    _ process: ProcessRecord, in project: Project, evidence: Evidence, from session: SessionID?
  ) {
    place(
      AttributedProcess(
        process: process, evidence: evidence, kind: kind(of: process), isOrphan: true,
        formerSession: session),
      in: project)
  }

  private mutating func place(_ attributed: AttributedProcess, in project: Project) {
    loose[project, default: []].append(attributed)
    looseByPID[attributed.process.pid] = (project, attributed)
  }

  private func ordered(_ processes: [AttributedProcess], first root: Int32?) -> [AttributedProcess]
  {
    processes.sorted { left, right in
      if left.process.pid == root { return true }
      if right.process.pid == root { return false }
      return left.process.pid < right.process.pid
    }
  }
}
