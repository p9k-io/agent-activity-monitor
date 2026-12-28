import AAMCore
import AAMPlatform

/// What came of a click on the button of a Cleanup's dialog.
public enum ConfirmedCleanup: Sendable, Equatable {
  /// There is something the person was not told. Nothing has ended, and they have to be asked again,
  /// with this on show.
  case asksAgain(CleanupProposal)
  /// Nothing of what they saw ran any more.
  case hasEnded
  case finished(CleanupReport)
}

extension ProcessControl {
  /// Does what a person has just agreed to: what was on show ends as far as it still runs, and
  /// nothing else does.
  ///
  /// The dialog may have been open for an hour, so this goes by a look of its own.
  ///
  /// - Parameters:
  ///   - shown: What was on show when they clicked.
  ///   - subject: What they had asked for.
  ///   - look: Takes a look now, and says which Cleanup requests there are. Nothing may be ended
  ///     because of such a look, or this would go by processes that are gone already.
  @concurrent
  public func confirm(
    _ shown: CleanupProposal, for subject: CleanupSubject,
    looking look: @Sendable (SampleDetail) async -> (sample: Sample, requests: [CleanupRequest])
  ) async -> ConfirmedCleanup {
    let (sample, requests) = await look(.sockets)
    switch CleanupProposer(of: sample, requests: requests).confirm(shown, for: subject) {
    case .hasEnded: return .hasEnded
    case .asksAgain(let proposal): return .asksAgain(proposal)
    case .goesAhead(let confirmed):
      var result = CleanupResult()
      var hasShutDown = false
      switch confirmed.means {
      case .endProcesses: result = await carryOut(confirmed)
      case .shutDownSimulator(let device): hasShutDown = await shutDownSimulator(device: device)
      }
      let after = await look([]).sample.observation.snapshot
      let report = CleanupReport(
        of: confirmed, shown: shown, confirming: sample.observation, facts: sample.facts,
        ended: result.ended, endedByForce: result.endedByForce, refused: result.refused,
        hasShutDown: hasShutDown, after: after, usedBefore: sample.machine?.memory.used)
      return report.didNothing ? .hasEnded : .finished(report)
    }
  }
}
