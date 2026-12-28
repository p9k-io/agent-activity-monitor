import AAMCleanup
import AAMCore
import AAMPlatform
import Foundation

/// A Cleanup a person is looking at: proposed, being carried out, or finished.
struct CleanupFlow: Identifiable, Equatable {
  enum Stage: Equatable {
    case proposed
    case running
    case finished(CleanupReport)
  }

  /// What the person has asked for.
  let subject: CleanupSubject
  let proposal: CleanupProposal
  var stage = Stage.proposed

  var id: String { proposal.id }
}

/// What a Cleanup did.
enum CleanupReport: Equatable {
  case processes(CleanupRequest.Outcome)
  case simulator(shutDown: Bool)
}

extension AppModel {
  /// Shows a proposal for a person to confirm. Nothing is ended by this.
  ///
  /// It is made from a look of its own. What the views show may be seconds old, and who is
  /// connected with whom is found out only when somebody needs to know.
  func propose(_ subject: CleanupSubject) {
    Task {
      await look(.sockets)
      // Another one may have opened meanwhile, and a person may be reading it.
      guard let proposer, let proposal = await Self.proposal(for: subject, by: proposer),
        cleanup == nil
      else { return }
      cleanup = CleanupFlow(subject: subject, proposal: proposal)
    }
  }

  /// Carries out the Cleanup that is on show. Call it only from the button a person confirms
  /// the Cleanup with.
  func carryOutCleanup() async {
    guard let flow = cleanup, flow.stage == .proposed, flow.proposal.canProceed else { return }
    cleanup?.stage = .running
    let proposal = flow.proposal
    let report: CleanupReport
    switch proposal.means {
    case .endProcesses:
      // Exactly what the dialog listed, not what the same request would cover by now.
      report = .processes(await mac.control.carryOut(proposal).outcome)
    case .shutDownSimulator(let device):
      report = .simulator(shutDown: await mac.control.shutDownSimulator(device: device))
    }
    if var request = proposal.request, case .processes(let outcome) = report {
      request.status = .done
      request.decidedAt = mac.now()
      request.outcome = outcome
      await record(request)
    }
    if cleanup?.id == flow.id {
      cleanup?.stage = .finished(report)
    }
    lookSoon()
  }

  /// Turns a Cleanup request down. Nothing is ended.
  func deny(_ request: CleanupRequest) {
    var decided = request
    decided.status = .denied
    decided.decidedAt = mac.now()
    Task { await record(decided) }
  }

  /// Working out a proposal takes a moment, so it is kept off the main thread.
  @concurrent
  nonisolated private static func proposal(
    for subject: CleanupSubject, by proposer: CleanupProposer
  ) async -> CleanupProposal? {
    proposer.proposal(for: subject)
  }
}
