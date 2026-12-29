/// Words a Cleanup as a proposal a person can judge, from what one look found.
///
/// Nothing is ended here. A proposal says what a Cleanup would do; carrying it out is up to the
/// app, after a person has confirmed it.
public struct CleanupProposer: Sendable {
  let reading: Reading
  let groups: [LoadGroup]
  let facts: MachineFacts
  private let planner: CleanupPlanner
  private let memory: Memory
  private let findings: [StaleFinding]
  private let requests: [CleanupRequest]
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
    proposal(for: subject, madeAgainFor: nil)
  }

  /// - Parameter shown: What a person has just said yes to. Whatever of it still runs is a part of
  ///   the new proposal as well.
  func proposal(
    for subject: CleanupSubject, madeAgainFor shown: CleanupProposal?
  ) -> CleanupProposal? {
    // Only what somebody asks about is worked out, so that a look costs nothing for it.
    let look = LookIndex(
      reading: reading, memory: memory, facts: facts, planner: planner,
      now: reading.snapshot.takenAt, catalog: catalog, projects: DirectoryAsProject(),
      places: ProjectPlaces())
    return ProposalMaker(
      look: look, judged: JudgedFindings(findings, in: look), groups: groups, requests: requests,
      shown: shown
    ).proposal(for: subject)
  }

  /// Whether this very process ran at the look. One that only waits to be collected did not.
  func runs(_ key: ProcessRecord.Key) -> Bool {
    reading.tree.process(key.pid).map { $0.key == key && !$0.isZombie } ?? false
  }

  /// What slowing something down comes to. Nil when it is not there any more, for what cannot be
  /// slowed down as a whole, and for what no Cleanup may touch either.
  ///
  /// It always takes along what a process has started. Whatever that starts from now on is slow in
  /// any case. An application takes along what macOS has started for it as well.
  public func slowdown(of subject: CleanupSubject) -> Slowdown? {
    slowdown(of: subject, as: proposal(for: subject))
  }

  /// - Parameter proposal: What ending it would come to. That tells whom a person means, and it is
  ///   worked out only when nothing else does.
  func slowdown(
    of subject: CleanupSubject, as proposal: @autoclosure () -> CleanupProposal?
  ) -> Slowdown? {
    let asked = slowable(subject, as: proposal)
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
  private func slowable(
    _ subject: CleanupSubject, as proposal: () -> CleanupProposal?
  ) -> [ProcessRecord.Key] {
    switch subject {
    case .process(let key, withWhatItStarted: true): return [key]
    case .session(let id):
      let session = reading.sessions.first { $0.id == id }
      guard let session, session.cannotSlowDownReason == nil else { return [] }
      return proposal()?.asked ?? []
    case .group(let id):
      guard let group = groups.first(where: { $0.id == id }) else { return [] }
      switch group.kind {
      case .session(let session): return slowable(.session(session), as: proposal)
      // A person may be asked to quit an application to end these. That one is not what is busy.
      case .virtualMachine, .simulator, .pages: return group.processes
      case .engine, .application, .program:
        guard let proposal = proposal(), proposal.canProceed else { return [] }
        // Whatever macOS has started for an application does not hang below its main process.
        return proposal.asked + group.processes.filter { !proposal.asked.contains($0) }
      }
    case .process, .processes, .findings, .request: return []
    }
  }

  /// Who asked for a Cleanup request, in a sentence.
  public func origin(of request: CleanupRequest) -> String { reading.origin(of: request) }
}

extension Reading {
  /// Who asked for a Cleanup request, in a sentence.
  func origin(of request: CleanupRequest) -> String {
    if let harness = request.engine {
      return "Asked for inside \(harness.ownServer). Which Session asked cannot be told."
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
