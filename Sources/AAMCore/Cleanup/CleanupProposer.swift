/// Words a Cleanup as a proposal a person can judge, from what one look found.
///
/// Nothing is ended here. A proposal says what a Cleanup would do; carrying it out is up to the
/// app, after a person has confirmed it.
public struct CleanupProposer: Sendable {
  private let reading: Reading
  private let planner: CleanupPlanner
  private let memory: Memory
  private let findings: [StaleFinding]
  private let groups: [LoadGroup]
  private let requests: [CleanupRequest]
  private let facts: MachineFacts
  private let catalog: ProgramCatalog

  /// - Parameters:
  ///   - planner: Knows what may be ended and what must be left running.
  ///   - findings: What is Stale by the thresholds a person chose.
  ///   - groups: What the load was sorted into.
  ///   - requests: The Cleanup requests there are.
  public init(
    reading: Reading, planner: CleanupPlanner, memory: Memory, findings: [StaleFinding],
    groups: [LoadGroup], requests: [CleanupRequest], facts: MachineFacts,
    catalog: ProgramCatalog = .standard
  ) {
    self.reading = reading
    self.planner = planner
    self.memory = memory
    self.findings = findings
    self.groups = groups
    self.requests = requests
    self.facts = facts
    self.catalog = catalog
  }

  /// What ending something would come to. Nil when it is not there any more, and for what cannot
  /// be ended as a whole.
  public func proposal(for subject: CleanupSubject) -> CleanupProposal? {
    // Only what somebody asks about is worked out, so that a look costs nothing for it.
    let look = LookIndex(
      reading: reading, memory: memory, facts: facts, planner: planner,
      now: reading.snapshot.takenAt, catalog: catalog, projects: DirectoryAsProject(),
      places: ProjectPlaces())
    return ProposalMaker(
      look: look, judged: JudgedFindings(findings, in: look), groups: groups, requests: requests
    ).proposal(for: subject)
  }

  /// What slowing something down comes to. Nil when it is not there any more, for what cannot be
  /// slowed down as a whole, and for what no Cleanup may touch either.
  ///
  /// It always takes along what a process has started. Whatever that starts from now on is slow in
  /// any case.
  public func slowdown(of subject: CleanupSubject) -> Slowdown? {
    let asked = slowable(subject)
    let members = planner.plan(for: asked, in: reading.tree).ending.filter {
      planner.mayEnd($0) && !facts.slowed.contains($0.key)
    }
    let root = asked.lazy.compactMap { key in members.first { $0.key == key } }.first
    guard let root else { return nil }
    let names = ProcessNames(inducedLoad: facts.inducedLoad, catalog: catalog)
    return Slowdown(
      root: root.key, name: names.program(of: root).recordedName, members: members.map(\.key),
      since: reading.snapshot.takenAt)
  }

  /// The processes a person means when they slow something down. Empty for what is no single thing.
  private func slowable(_ subject: CleanupSubject) -> [ProcessRecord.Key] {
    switch subject {
    case .process(let key, withWhatItStarted: true): return [key]
    case .session(let id):
      let session = reading.sessions.first { $0.id == id }
      guard let session, session.cannotSlowDownReason == nil else { return [] }
      return proposal(for: subject)?.asked ?? []
    case .group(let id):
      guard let group = groups.first(where: { $0.id == id }) else { return [] }
      switch group.kind {
      case .session(let session): return slowable(.session(session))
      // A person may be asked to quit an application to end these. That one is not what is busy.
      case .virtualMachine, .simulator, .pages: return group.processes
      case .engine, .application, .program: return proposal(for: subject)?.asked ?? []
      }
    case .process, .processes, .findings, .request: return []
    }
  }

  /// The findings a person can clean up with one confirmation. What runs a container or a virtual
  /// machine is left out: nobody can tell who uses what is in there, so each of them is a decision
  /// of its own.
  public func cleanableTogether(_ findings: [StaleFinding]) -> [StaleFinding] {
    let kinds = Dictionary(
      (reading.inventory.projects.flatMap { $0.sessions.flatMap(\.processes) + $0.loose }
        + reading.inventory.engines.flatMap(\.processes)).map { ($0.process.pid, $0.kind) },
      uniquingKeysWith: { first, _ in first })
    return findings.filter { finding in
      finding.canCleanUp
        && !planner.plan(for: finding.processes, in: reading.tree).ending.contains { process in
          let kind = kinds[process.pid] ?? catalog.kind(of: process)
          return kind == .container || kind == .virtualMachine
        }
    }
  }

  /// Who asked for a Cleanup request, in a sentence.
  public func origin(of request: CleanupRequest) -> String { reading.origin(of: request) }
}

extension Reading {
  /// Who asked for a Cleanup request, in a sentence.
  func origin(of request: CleanupRequest) -> String {
    if let engine = request.engine {
      return "Asked for inside the shared \(engine.label) service. "
        + "Which Session asked cannot be told."
    }
    guard let requester = request.requester else { return "Asked for from outside any Session." }
    let sessions = inventory.projects.lazy.flatMap(\.sessions).map(\.session)
    guard let session = sessions.first(where: { $0.id == requester }) else {
      return "Asked for by a Session that has ended."
    }
    return "Asked for by the Session \"\(session.displayTitle)\", "
      + "\(session.id.harness.label) in \(session.project.name)."
  }
}

extension LoadGroup {
  /// The command that proposes a Cleanup of this group, or nil when it can only be shown.
  public var cleanupCommand: String? {
    switch kind {
    case .session: isWindowless ? nil : "End Session…"
    case .pages: "End…"
    case .simulator(.some): "Shut Down…"
    case .simulator(nil), .virtualMachine, .engine, .application, .program: nil
    }
  }
}
