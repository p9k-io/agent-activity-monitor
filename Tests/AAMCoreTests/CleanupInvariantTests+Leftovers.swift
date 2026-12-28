import AAMCore

/// What Sessions that have ended left behind.
extension CleanupInvariantTests.Case {
  /// Every process that is there because of a Session that has ended, and those of which that is
  /// not to be told so simply.
  var leftBehind: (certain: Set<Int32>, unclear: Set<Int32>) {
    // The end of a Session that nobody ever saw cannot be told as long as something of it is new.
    let mayBeThere = now.specs.contains { $0.isNew && !["gone", nil].contains(marker(of: $0)) }
    var certain: Set<Int32> = []
    var unclear: Set<Int32> = []
    for spec in now.specs {
      let isOld = marker(of: spec) == "gone" || !mayBeThere
      // What a dev server runs is judged by what that does, and nobody has asked yet whether
      // launchd runs what is new. Of a tool that has ended nobody can tell what works for it.
      let isInOther = family(of: spec).contains { $0.isDevServer || $0.isNew || $0.isZombie }
      if spec.user != 501 || isInOther || !isOld {
        unclear.insert(spec.pid)
      } else if isLeftBehind(spec) {
        certain.insert(spec.pid)
      }
    }
    return (certain, unclear)
  }

  private func isLeftBehind(_ spec: RandomMac.Spec) -> Bool {
    let isElsewhere = family(of: spec).contains { step in
      step.isEngine || step.path.hasPrefix("/Applications/")
        || now.sessions.contains { ($0.openWindows + $0.branches).contains(step.key) }
    }
    guard !isElsewhere, let marker = marker(of: spec) else { return false }
    return !now.sessions.contains { $0.id.value == marker }
  }

  /// The marker that tells whose a process is: its own, or else that of whoever has started it. A
  /// process manager runs things for everybody, so its own tells nothing about them.
  private func marker(of spec: RandomMac.Spec) -> String? {
    // What the system runs for a tool has none of its own.
    let isHeld = now.machineOfTool?.machine.pid == spec.pid
    if !isHeld, let marker = spec.markers["ID"] { return marker }
    return starter(of: spec).flatMap { $0.isManager ? nil : marker(of: $0) }
  }

  /// A process, who has started it, who has started that one, and so on.
  private func family(of spec: RandomMac.Spec) -> [RandomMac.Spec] {
    Array(sequence(first: spec) { starter(of: $0) })
  }
}

extension CleanupInvariantTests {
  /// Everything wrong with what is said to have been left behind. Whoever wants one finding gone
  /// must not be offered another one with it.
  func faults(inLeftoversOf row: Case, tally: inout Tally) -> [String] {
    let found = row.look.findings.filter { finding in
      if case .orphan = finding.reason { true } else { false }
    }.flatMap(\.processes).map(\.pid)
    let (certain, unclear) = row.leftBehind
    tally.leftBehind += certain.count
    let faults =
      Set(found).subtracting(certain).subtracting(unclear).map {
        ($0, "is said to be left behind, and nothing tells that it was")
      } + certain.subtracting(found).map { ($0, "was left behind, and nobody says so") }
      + Dictionary(grouping: found, by: \.self).filter { $1.count > 1 }.keys.map {
        ($0, "was found twice")
      }
    return faults.sorted { $0.0 < $1.0 }.map { "seed \(row.seed): \($0) \($1)" }
  }
}
