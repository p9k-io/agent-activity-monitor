/// What a click on the button of a Cleanup's dialog leads to.
public enum CleanupConfirmation: Sendable, Equatable {
  /// This is carried out, and nothing else.
  case goesAhead(CleanupProposal)
  /// There is something the person was not told, so nothing ends and they are asked again, with
  /// this on show.
  case asksAgain(CleanupProposal)
  /// Nothing of what they saw runs any more.
  case hasEnded
}

extension CleanupProposer {
  /// Decides what becomes of a proposal a person has just said yes to. This has to be a proposer of
  /// a look that was taken after that, because the dialog may have been open for an hour.
  public func confirm(
    _ shown: CleanupProposal, for subject: CleanupSubject
  ) -> CleanupConfirmation {
    let left = shown.ending.map(\.id).filter { runs($0) }
    guard !left.isEmpty else { return .hasEnded }
    // A Session can be gone while something it has started goes on, and a group can have become
    // several. The person has said yes to what was on the list all the same.
    guard
      let proposal = proposal(for: subject, madeAgainFor: shown)
        ?? proposal(for: .processes(left), madeAgainFor: shown)
    else { return .hasEnded }
    // Whoever has read that something ends must not find out later that it goes on.
    guard let confirmed = proposal.confirmed(as: shown), confirmed.canProceed,
      Set(confirmed.ending.map(\.id)).isSuperset(of: left)
    else { return .asksAgain(proposal) }
    return .goesAhead(confirmed)
  }
}
