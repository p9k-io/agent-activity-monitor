import AAMCore

/// Whom a dialog has to name, because they go on without something they use.
extension CleanupInvariantTests.Case {
  /// Somebody who uses what ends.
  struct User: Hashable {
    /// Nil when nobody can see who it is.
    var pid: Int32?
    /// The way a caution has it: empty for one that nobody can name.
    var name = ""
    /// Whether it reads what is written there, and nothing else.
    var isReading = false
  }

  /// Those a person has to be told about, and those a person may be told about besides. Nil when
  /// macOS does not say, and for an engine, of which only the Sessions in it are told.
  func users(of proposal: CleanupProposal) -> (certain: Set<User>, possible: Set<User>)? {
    guard now.connections != nil, !isAboutEngine else { return nil }
    let ending = Set(proposal.ending.map(\.id.pid))
    let users = Set(ending.flatMap(users)).filter { $0.pid.map(ending.contains) != true }
    return (users.filter { !mayGo($0) }, users)
  }

  /// Whether somebody may be left out, because they can go as well. That counts only for whoever
  /// ends what is Stale.
  private func mayGo(_ user: User) -> Bool {
    guard case .findings = subject, let spec = user.pid.flatMap(now.spec) else { return false }
    return (!now.works(spec) || spec.isOwnServer)
      && look.findings.contains { $0.canCleanUp && $0.processes.contains(spec.key) }
  }

  private func users(of pid: Int32) -> [User] {
    let calling = (now.connections ?? []).filter { $0.server == pid }.map { named($0.client) }
    // Nobody sees what a process of somebody else holds open.
    guard !now.isHidden(pid) else { return calling }
    let writing = now.pipes.filter { $0.to == pid }.compactMap { holder($0.from, for: [pid]) }
    let reading = ([pid] + filters(behind: pid)).flatMap { writer in
      readers(of: writer, for: pid).filter { !isFilter($0) && !readsTools($0) }
        .compactMap { holder($0, for: [pid, writer]) }
    }
    return calling + writing + reading.map { User(pid: $0.pid, name: $0.name, isReading: true) }
  }

  /// The filters that get what a process writes, one from the other.
  private func filters(behind pid: Int32) -> [Int32] {
    var found: [Int32] = []
    var writers = [pid]
    while let writer = writers.popLast() {
      let next = readers(of: writer, for: pid).filter { isFilter($0) && !found.contains($0) }
      found += Set(next)
      writers += Set(next)
    }
    return found
  }

  /// Whoever reads what one process writes, as far as that matters to somebody whose own output
  /// ends up there. A shell that has started another one of them reads nothing itself.
  private func readers(of writer: Int32, for pid: Int32) -> [Int32] {
    let all = now.pipes.map { $0.from == writer ? $0.to : nil }.compactMap(\.self)
      .filter { holder($0, for: [pid, writer]) != nil }
    return all.filter { reader in
      guard !now.isHidden(reader), now.spec(reader)?.isShell == true else { return true }
      return !all.compactMap(now.spec).filter { !now.isHidden($0.pid) }.flatMap(ancestors)
        .contains { $0.pid == reader }
    }
  }

  /// Who holds the other end of a pipe. Nil for whoever has started one of these processes, because
  /// that is there to see it end, and for somebody of whom nobody can tell whether they have.
  private func holder(_ pid: Int32, for processes: [Int32]) -> User? {
    let starters = processes.compactMap(now.spec).flatMap(ancestors).map(\.pid)
    if now.isHidden(pid) { return starters.contains(where: now.isHidden) ? nil : User() }
    return starters.contains(pid) ? nil : named(pid)
  }

  /// Somebody who is gone by now has no name.
  private func named(_ pid: Int32) -> User {
    User(pid: pid, name: now.spec(pid).map(name) ?? "")
  }

  /// What a person knows a process by.
  func name(of spec: RandomMac.Spec) -> String {
    spec.isDockers ? "Docker Desktop" : ProgramCatalog.standard.program(of: spec.record).name
  }

  private func isFilter(_ pid: Int32) -> Bool {
    !now.isHidden(pid) && now.spec(pid)?.isFilter == true
  }

  /// Whether it is a Harness that goes on when nobody writes any more. It ends when that was its
  /// input.
  private func readsTools(_ pid: Int32) -> Bool {
    !now.isHidden(pid) && now.spec(pid).map { $0.isHarness && !$0.readsInput } == true
  }
}

extension CleanupInvariantTests {
  /// Everything wrong with whom a dialog names as connected to what ends.
  func faults(inUsersOf proposal: CleanupProposal, of row: Case, tally: inout Tally) -> [String] {
    let key = "client:"
    let told = Set(
      proposal.keys.filter { $0.hasPrefix(key) }.map { String($0.dropFirst(key.count)) })
    let (certain, possible) = row.users(of: proposal) ?? ([], [])
    let isAlone = Dictionary(grouping: certain, by: \.name).mapValues { $0.allSatisfy(\.isReading) }
    tally.users += isAlone.count
    tally.readers += isAlone.values.count { $0 }
    tally.fed += certain.count { user in
      user.isReading && user.pid.flatMap(row.now.spec)?.isHarness == true
    }
    return Set(certain.map(\.name)).subtracting(told).sorted().map {
      "seed \(row.seed), \(row.subject): the dialog does not name \"\($0)\""
    }
      + told.subtracting(possible.map(\.name)).sorted().map {
        "seed \(row.seed), \(row.subject): the dialog names \"\($0)\", who does not need it"
      }
  }
}
