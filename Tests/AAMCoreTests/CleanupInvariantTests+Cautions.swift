import AAMCore

/// What else a dialog has to say about what ends.
extension CleanupInvariantTests.Case {
  /// What ends and is started again by a process manager that goes on.
  func returning(in proposal: CleanupProposal) -> [RandomMac.Spec] {
    let ending = Set(proposal.ending.map(\.id))
    return now.specs.filter { spec in
      ending.contains(spec.key) && manager(of: spec).map { ending.contains($0.key) } == false
    }
  }

  /// What a person has pointed at although the app says that nobody needs it, or because of that.
  /// What ends only because of something else does not count. A Session and what was found together
  /// are one thing each, also when only a part of it is Stale by now.
  func stale(in proposal: CleanupProposal) -> Set<ProcessRecord.Key> {
    let ending = Set(proposal.ending.map(\.id))
    let found = ending.intersection(look.findings.filter(\.canCleanUp).flatMap(\.processes))
    if case .findings(let references) = subject {
      return references.map { ending.intersection(processes(of: $0)) }
        .filter { !found.isDisjoint(with: tops(of: $0)) }.reduce([]) { $0.union($1) }
    }
    if let session = now.sessions.first(where: {
      subject == .session($0.id) || subject == .group("session:\($0.id)")
    }) {
      return found.isDisjoint(with: session.openWindows) ? [] : asked
    }
    return found.intersection(tops(of: asked.intersection(ending)))
  }

  /// Those of some processes that none of the others takes along.
  private func tops(of keys: Set<ProcessRecord.Key>) -> [ProcessRecord.Key] {
    now.specs.filter { keys.contains($0.key) && !takes($0, along: keys.subtracting([$0.key])) }
      .map(\.key)
  }

  /// Whether a process ends because one of these does. Whatever must stay keeps all below it, but
  /// an application takes along whatever it has started.
  func takes(_ spec: RandomMac.Spec, along tops: Set<ProcessRecord.Key>) -> Bool {
    var isHeld = obstacle(to: spec) != nil
    for above in ancestors(of: spec) {
      if obstacle(to: above) != nil { isHeld = true } else if above.isApplication { isHeld = false }
      if !isHeld, tops.contains(above.key) { return true }
    }
    return false
  }

  /// What ends with some processes, although nobody has called it Stale or asked for it. A Session
  /// that ends and an application speak for what they have started.
  func alsoEnding(
    with tops: Set<ProcessRecord.Key>, in proposal: CleanupProposal
  ) -> [RandomMac.Spec] {
    let ending = Set(proposal.ending.map(\.id))
    let closing = now.sessions.filter { $0.openWindows.contains(where: ending.contains) }
    let told = asked.union(named).union(look.findings.flatMap(\.processes))
      .union(proposal.applications).union(proposal.leftToApplications.map(\.key))
      .union(closing.flatMap { started(by: $0) + $0.branches })
    return now.specs.filter { spec in
      ending.contains(spec.key) && !told.contains(spec.key) && takes(spec, along: tops)
        // What an engine runs for a Session ends together with it only here and there.
        && !ancestors(of: spec).contains { above in
          closing.contains { $0.branches.contains(above.key) }
        }
    }
  }

  /// The process manager that has started a process. A shell may have done so for it, and whoever
  /// has ended does nothing any more.
  private func manager(of spec: RandomMac.Spec) -> RandomMac.Spec? {
    var above = starter(of: spec)
    while let next = above, next.isShell || next.isZombie { above = starter(of: next) }
    return above.flatMap { $0.isManager ? $0 : nil }
  }
}

extension CleanupInvariantTests {
  /// Everything a dialog keeps quiet about or makes up.
  func faults(inCautionsOf proposal: CleanupProposal, of row: Case, tally: inout Tally) -> [String]
  {
    let texts = proposal.cautions.map(\.text)
    let returning = row.returning(in: proposal)
    tally.returning += returning.count

    let ending = Set(proposal.ending.map(\.id))
    let terminals = row.now.specs.filter { $0.isTerminalServer && ending.contains($0.key) }
    tally.terminals += terminals.count

    var faults: [String] = []
    if returning.isEmpty == texts.contains("It comes back: PM2 starts it again.") {
      faults.append("is wrong about what starts \(returning.map(\.pid)) again")
    }
    if terminals.isEmpty == texts.contains(where: { $0.hasPrefix("It holds terminals") }) {
      faults.append("is wrong about the terminals in \(terminals.map(\.pid))")
    }
    faults += doubts(inCautionsOf: proposal, of: row, tally: &tally)
    return faults.map { "seed \(row.seed), \(row.subject): \($0): \(texts)" }
  }

  /// The same for what the app has to say only about what it calls Stale.
  private func doubts(
    inCautionsOf proposal: CleanupProposal, of row: Case, tally: inout Tally
  ) -> [String] {
    guard !proposal.ending.isEmpty else { return [] }
    let ending = Set(proposal.ending.map(\.id))
    let stale = row.stale(in: proposal)
    let isAboutFindings = if case .findings = row.subject { true } else { false }
    let isClaimed = isAboutFindings || !stale.isEmpty
    let unwatched = row.now.specs.filter { spec in
      ending.contains(spec.key) && row.now.isUnwatched(spec)
        && (stale.contains(spec.key) || row.takes(spec, along: stale))
    }
    let others = row.alsoEnding(with: stale, in: proposal)
    tally.alsoEnding += others.count

    let expected = [
      ("macOS does not say whether it keeps", isClaimed && !row.now.tellsAwake),
      ("macOS does not say whether a virtual machine", isClaimed && !row.now.tellsMachines),
      (
        "Nobody has watched whether",
        unwatched.contains { row.obstacle(to: $0) == nil && !row.keepsUp($0, among: ending) }
      ),
    ]
    if !isAboutFindings { tally.doubts += expected.count { $0.1 } }
    // Whether the server of a window was watched does not matter when both end, and what has to
    // stay ends with an application at most. That a dialog says so all the same does no harm.
    let isOnlyAboutThose = !unwatched.isEmpty && !expected[2].1
    return expected.dropLast(isOnlyAboutThose ? 1 : 0).compactMap { words, isExpected in
      proposal.cautions.contains { $0.text.hasPrefix(words) } == isExpected
        ? nil : "\(isExpected ? "does not say" : "says") that \(words)"
    }
      + Set(others.map(row.name)).filter { !proposal.keys.contains("alsoEnds:\($0)") }.map {
        "does not say that \($0) ends too"
      }
  }

  /// Every finding of which the Verdict and the dialog do not say the same. Whether a dialog tells
  /// all there is to tell is looked at elsewhere, so whatever holds for that holds for the Verdict.
  ///
  /// It takes as long as everything else together, so not every Mac is asked.
  func faults(inVerdictsOf row: Case, tally: inout Tally) -> [String] {
    guard row.seed.isMultiple(of: 3) else { return [] }
    let findings = row.look.findings.filter(\.canCleanUp)
    let scene = row.now.scene
    let profiler = ProcessProfiler(
      reading: row.look.reading, usage: scene.usage, memory: scene.knownMemory, findings: findings,
      facts: scene.facts, planner: scene.planner, now: VerdictScene.now)
    return findings.compactMap { finding in
      let sharing = findings.filter { !Set($0.processes).isDisjoint(with: finding.processes) }
      // Nobody sees the Sessions of somebody else, so none has a window that runs for them.
      let isForeign = row.now.sessions.contains { session in
        session.id == finding.session
          && session.openWindows.contains { row.now.spec($0.pid)?.user != 501 }
      }
      guard sharing.count == 1, !isForeign, let first = finding.processes.first,
        let verdict = profiler.profile(of: first.pid)?.verdict, verdict.kind != .leaveIt,
        let dialog = row.look.proposer.proposal(for: .findings([FindingReference(finding)]))
      else { return nil }
      let agrees: Bool
      if verdict.kind == .canGo {
        tally.goes += 1
        agrees =
          dialog.canProceed && !dialog.keys.contains("comesBack")
          && DialogAgreesWithVerdictTests().objections(dialog).isEmpty
      } else {
        // About what has to stay there is nothing to say.
        let silent = ["stubborn", "mayContinue:", "onlyWindow:"]
        agrees =
          !dialog.canProceed || dialog.keys.contains { !silent.contains(where: $0.hasPrefix) }
      }
      return agrees
        ? nil
        : "seed \(row.seed): \"\(verdict.reason)\" about \(first.pid), and the dialog says "
          + "\(dialog.cautions.map(\.text))"
    }
  }
}
