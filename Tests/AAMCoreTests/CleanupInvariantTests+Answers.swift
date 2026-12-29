import AAMCore

/// What becomes of a yes to a dialog that may have been open for an hour.
extension CleanupInvariantTests.Case {
  /// What was on show and still runs.
  var left: Set<ProcessRecord.Key> {
    Set(shown.ending.map(\.id)).filter { key in
      now.spec(key.pid).map { $0.key == key && !$0.isZombie } ?? false
    }
  }

  /// Whether a dialog has something to say that this one has not said, or does something to one of
  /// these processes that a person was not told.
  fileprivate func hasNews(in proposal: CleanupProposal) -> Bool {
    let ending = Set(proposal.ending.map(\.id))
    let onlyAsked = Set(shown.applications + shown.leftToApplications.map(\.key))
    return !Set(proposal.keys).isSubset(of: shown.keys) || !left.isSubset(of: ending)
      || proposal.targets.contains { onlyAsked.contains($0.id) }
  }
}

extension CleanupInvariantTests {
  /// What is carried out when a person says yes, and everything that is wrong with the answer they
  /// get. Nothing is carried out when they are asked again.
  func answer(to row: Case, tally: inout Tally) -> (confirmed: CleanupProposal?, faults: [String]) {
    // There is no button to say yes with.
    guard row.shown.canProceed else { return (nil, []) }
    func faults(_ what: String...) -> [String] {
      what.map { "seed \(row.seed), \(row.subject): \($0)" }
    }
    switch row.look.proposer.confirm(row.shown, for: row.subject) {
    case .hasEnded:
      return (nil, row.left.isEmpty ? [] : faults("\(row.left.map(\.pid)) are still there"))
    case .goesAhead(let confirmed):
      let staying = row.left.subtracting(confirmed.ending.map(\.id))
      return (
        confirmed,
        staying.isEmpty ? [] : faults("\(staying.map(\.pid)) were on show and go on in silence")
      )
    case .asksAgain(let proposal):
      tally.stopped += 1
      guard row.hasNews(in: proposal) else { return (nil, faults("asks again about nothing")) }
      // Nothing has changed since then, so whoever has read that as well can say yes.
      let second = row.look.proposer.confirm(proposal, for: row.subject)
      guard proposal.canProceed else { return (nil, []) }
      guard case .goesAhead(let confirmed) = second else {
        return (nil, faults("asks a third time: \(proposal.keys)"))
      }
      return (
        nil,
        confirmed.ending == proposal.ending
          ? [] : faults("ends something else than it said the second time")
      )
    }
  }

  /// Everything in a new dialog that has nothing to do with what a person has asked for. What an
  /// application takes along is up to that.
  func faults(inReachOf proposal: CleanupProposal, of row: Case) -> [String] {
    let left = Set(proposal.leftToApplications.map(\.key))
    return row.now.specs.filter { spec in
      proposal.ending.contains { $0.id == spec.key } && !left.contains(spec.key)
        && !row.reaches(spec)
    }.map { "seed \(row.seed), \(row.subject): \($0.pid) has nothing to do with it" }
  }
}
