import AAMCore
import Testing

/// What else a dialog has to say about what ends.
extension CleanupInvariantTests.Case {
  /// What ends and is started again by a process manager that goes on, each with that one.
  func returning(
    in proposal: CleanupProposal
  ) -> [(process: RandomMac.Spec, manager: RandomMac.Spec)] {
    let ending = Set(proposal.ending.map(\.id))
    return now.specs.filter { ending.contains($0.key) }.compactMap { spec in
      manager(of: spec).flatMap { ending.contains($0.key) ? nil : (process: spec, manager: $0) }
    }
  }

  /// What supervisord runs and stops when that ends, whether it is ended as well or not.
  func supervised(in proposal: CleanupProposal) -> [RandomMac.Spec] {
    let ending = Set(proposal.ending.map(\.id))
    return now.specs.filter { spec in
      !spec.isZombie
        && parent(of: spec).map { $0.isSupervisord && ending.contains($0.key) } == true
    }
  }

  /// Whether a process runs in a terminal server that goes on, where a person may have started it.
  /// Whatever a Harness in there has started is that one's.
  func staysInTerminal(_ spec: RandomMac.Spec, of proposal: CleanupProposal) -> Bool {
    let nearest = ([spec] + ancestors(of: spec)).first { $0.isTerminalServer || $0.isHarness }
    guard let nearest, nearest.isTerminalServer else { return false }
    return !proposal.ending.contains { $0.id == nearest.key }
  }

  /// What a person keeps that has started something that ends, and does not end itself.
  func keptStarters(in proposal: CleanupProposal) -> [Kept] {
    let ending = Set(proposal.ending.map(\.id))
    let above = now.specs.filter { ending.contains($0.key) }.flatMap(ancestors).map(\.key)
    return now.kept.filter { above.contains($0.key) && !ending.contains($0.key) }
  }

  /// Whether a person keeps something of a finding, or something that has started it.
  func isKept(_ finding: StaleFinding) -> Bool {
    let specs = now.specs.filter { finding.processes.contains($0.key) }
    let around = Set((specs + specs.flatMap(ancestors)).map(\.key))
    return now.kept.contains { around.contains($0.key) }
  }

  /// The engines that are not ended and may end all the same, because whoever has started them does.
  /// A shell is only there to hand on what it was told, so whatever it runs ends with it, and it ends
  /// with whoever has told it. The one all windows share goes on without the window that has started
  /// it, but only when no shell was in between.
  func enginesLosingStarter(in proposal: CleanupProposal) -> [RandomMac.Spec] {
    let ending = Set(proposal.ending.map(\.id))
    return now.specs.filter { spec in
      guard spec.isEngine, !ending.contains(spec.key), let first = starter(of: spec),
        !(spec.isShared && first.isOpenCode)
      else { return false }
      var above = first
      while above.isShell, !goes(above, with: ending), let next = starter(of: above) {
        above = next
      }
      return goes(above, with: ending)
    }
  }

  /// The Sessions that do not end and may do so all the same: a window hangs below something that
  /// ends, or below an engine that may. Of one that goes on in a window elsewhere a person is told
  /// as well, unless they have read already that it loses one.
  func loose(in proposal: CleanupProposal) -> (sessions: Set<SessionID>, reopened: Set<SessionID>) {
    let ending = Set(proposal.ending.map(\.id))
    let around = ending.union(enginesLosingStarter(in: proposal).map(\.key))
    var loose: Set<SessionID> = []
    var reopened: Set<SessionID> = []
    for session in now.sessions {
      let windows = now.specs.filter { session.openWindows.contains($0.key) && !$0.isZombie }
      let staying = windows.filter { !ending.contains($0.key) }
      let count = staying.count { ancestors(of: $0).contains { around.contains($0.key) } }
      if count > 0, count == staying.count || staying.count == windows.count {
        loose.insert(session.id)
      }
      if !windows.isEmpty, count == staying.count { reopened.insert(session.id) }
    }
    return (loose, reopened)
  }

  /// Whether a process is one of those that end, or a shell runs it that does.
  private func goes(_ spec: RandomMac.Spec, with ending: Set<ProcessRecord.Key>) -> Bool {
    ending.contains(spec.key)
      || starter(of: spec).map { $0.isShell && goes($0, with: ending) } == true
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
    let supervised = row.supervised(in: proposal)
    tally.supervised += supervised.count
    let engines = row.enginesLosingStarter(in: proposal)
    tally.enginesLosingStarter += engines.count

    var faults: [String] = []
    // When there are several of them, a person has to look into it anyway.
    let managers = Set(returning.map(\.manager).map(row.name))
    let told = Set(
      ["PM2", "supervisord"].filter { texts.contains("It comes back: \($0) starts it again.") })
    if managers.isEmpty != told.isEmpty || !told.isSubset(of: managers) {
      faults.append("is wrong about what starts \(returning.map(\.process.pid)) again")
    }
    if terminals.isEmpty == texts.contains(where: { $0.hasPrefix("It holds terminals") }) {
      faults.append("is wrong about the terminals in \(terminals.map(\.pid))")
    }
    if supervised.isEmpty == texts.contains(where: { $0.hasPrefix("It keeps programs running") }) {
      faults.append("is wrong about what supervisord stops with \(supervised.map(\.pid))")
    }
    if engines.isEmpty == proposal.keys.contains("mayEnd:opencode") {
      faults.append("is wrong about whether the engines \(engines.map(\.pid)) may end")
    }
    let (loose, reopened) = row.loose(in: proposal)
    tally.loose += loose.count
    if Set(row.now.sessions.map(\.id).filter { proposal.keys.contains("mayEnd:\($0)") }) != loose {
      faults.append("is wrong about whether the Sessions \(loose) may end")
    }
    if Set(proposal.resume.map(\.session)) != reopened {
      faults.append("does not say how to reopen the Sessions \(reopened)")
    }
    let keptStarters = row.keptStarters(in: proposal)
    tally.keptStarters += keptStarters.count
    for kept in keptStarters
    where !texts.contains("You chose to keep \(kept.name). It started this and may end with it.") {
      faults.append("does not say that \(kept.key.pid) is kept and has started it")
    }
    faults += doubts(inCautionsOf: proposal, of: row, tally: &tally)
    return faults.map { "seed \(row.seed), \(row.subject): \($0): \(texts)" }
  }

  /// A person seldom ends a shell alone, and then there is seldom an engine or a Session below it. So
  /// here that happens to every shell above one.
  @Test func `what a shell runs ends with it, also when a person ends that alone`() {
    var faults: [String] = []
    var tally = Tally()
    for seed in 0..<1000 as Range<UInt64> {
      let mac = RandomMac(seed: seed)
      let shells = mac.shellsAboveOthers
      guard !shells.isEmpty else { continue }
      let look = mac.scene.look
      for shell in shells {
        let subject = CleanupSubject.process(shell.key, withWhatItStarted: false)
        guard let proposal = look.proposer.proposal(for: subject) else { continue }
        let row = Case(seed: seed, subject: subject, now: mac, look: look, shown: proposal)
        faults += self.faults(inCautionsOf: proposal, of: row, tally: &tally)
      }
    }

    #expect(faults.isEmpty, "\(faults.prefix(5).joined(separator: "\n"))")
    #expect(tally.enginesLosingStarter > 20)
    #expect(tally.loose > 20)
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
    let isDoubtful = unwatched.contains {
      row.obstacle(to: $0) == nil && !row.keepsUp($0, among: ending)
    }
    let others = row.alsoEnding(with: stale, in: proposal)
    tally.alsoEnding += others.count
    // Also of what is not Stale any more the app has said that nobody needs it.
    let claimed = isAboutFindings ? row.asked.intersection(ending) : stale
    let inTerminals = row.now.specs.filter { spec in
      ending.contains(spec.key) && row.staysInTerminal(spec, of: proposal)
        && (claimed.contains(spec.key) || row.takes(spec, along: claimed))
    }
    tally.inTerminals += inTerminals.count

    let expected = [
      ("macOS does not say whether it keeps", isClaimed && !row.now.tellsAwake),
      ("macOS does not say whether a virtual machine", isClaimed && !row.now.tellsMachines),
      ("It runs in tmux", !inTerminals.isEmpty), ("Nobody has watched whether", isDoubtful),
    ]
    if !isAboutFindings { tally.doubts += expected.count { $0.1 } }
    // Whether the server of a window was watched does not matter when both end, and what has to
    // stay ends with an application at most. That a dialog says so all the same does no harm.
    let isOnlyAboutThose = !unwatched.isEmpty && !isDoubtful
    return expected.dropLast(isOnlyAboutThose ? 1 : 0).compactMap { words, isExpected in
      proposal.cautions.contains { $0.text.hasPrefix(words) } == isExpected
        ? nil : "\(isExpected ? "does not say" : "says") that \(words)"
    }
      + Set(others.map(row.name)).filter { !proposal.keys.contains("alsoEnds:\($0)") }.map {
        "does not say that \($0) ends too"
      }
  }

  /// Every finding that opens no dialog, or of which the Verdict and the dialog do not say the same.
  /// Whether a dialog tells all there is to tell is looked at elsewhere, so whatever holds for that
  /// holds for the Verdict.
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
      guard let dialog = row.look.proposer.proposal(for: .findings([FindingReference(finding)]))
      else { return "seed \(row.seed): \(finding.id) is offered, and no dialog opens" }
      let sharing = findings.filter { !Set($0.processes).isDisjoint(with: finding.processes) }
      // Nobody sees the Sessions of somebody else, so none has a window that runs for them.
      let isForeign = row.now.sessions.contains { session in
        session.id == finding.session
          && session.openWindows.contains { row.now.spec($0.pid)?.user != 501 }
      }
      guard sharing.count == 1, !isForeign, let first = finding.processes.first,
        let verdict = profiler.profile(of: first.pid)?.verdict, verdict.kind != .leaveIt
      else { return nil }
      let agrees: Bool
      let isKept = row.isKept(finding)
      if isKept { tally.kept += 1 }
      if verdict.kind == .canGo {
        tally.goes += 1
        agrees =
          !isKept && dialog.canProceed && !dialog.keys.contains("comesBack")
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
