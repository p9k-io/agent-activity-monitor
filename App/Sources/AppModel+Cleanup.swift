import AAMCleanup
import AAMCore
import AAMPlatform
import AppKit
import Foundation

/// A Cleanup a person is looking at: proposed, being carried out, or finished.
struct CleanupFlow: Identifiable, Equatable {
  enum Stage: Equatable {
    case proposed
    case running
    case finished(CleanupReport)
  }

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
  var pendingRequests: [CleanupRequest] {
    requests.filter { $0.status == .pending }
  }

  /// Shows a proposal for a person to confirm. Nothing is ended by this.
  ///
  /// It is made from a look of its own. What the views show may be seconds old, and who is
  /// connected with whom is found out only when somebody needs to know.
  func propose(_ subject: CleanupSubject) {
    Task {
      if !isDemo { await look(.sockets) }
      // Another one may have opened meanwhile, and a person may be reading it.
      guard let proposer, let proposal = await Self.proposal(for: subject, by: proposer),
        cleanup == nil
      else { return }
      cleanup = CleanupFlow(proposal: proposal)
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
      report = .processes(await terminator.carryOut(proposal).outcome)
    case .shutDownSimulator(let device):
      report = .simulator(shutDown: await Self.shutDown(device))
    }
    if var request = proposal.request, case .processes(let outcome) = report {
      request.status = .done
      request.decidedAt = Date()
      request.outcome = outcome
      record(request)
    }
    if cleanup?.id == flow.id {
      cleanup?.stage = .finished(report)
    }
    run()
  }

  /// Turns a Cleanup request down. Nothing is ended.
  func deny(_ request: CleanupRequest) {
    var decided = request
    decided.status = .denied
    decided.decidedAt = Date()
    record(decided)
  }

  /// Where a Session's terminal lives, when its Host could be told.
  func place(of session: SessionID) -> HostPlace? {
    sample?.observation.places[session]
  }

  /// Brings a Session's terminal to the front: the Host's application, and the place in it
  /// when the Host can be told where.
  func show(_ place: HostPlace) {
    guard !isDemo else { return }
    NSRunningApplication(processIdentifier: place.hostPID)?.activate()
    Task { await Self.focus(place) }
  }

  @concurrent
  nonisolated private static func focus(_ place: HostPlace) async {
    _ = CmuxHost().show(place)
  }

  /// Where CPU time went over the last days, or nil when the store cannot be read.
  func usageReport(days: Int) async -> UsageReport? {
    #if DEBUG
      if isDemo { return DemoData.report }
    #endif
    guard let store else { return nil }
    return await Self.report(from: store, since: Date().addingTimeInterval(-Double(days) * 86_400))
  }

  @concurrent
  nonisolated private static func report(from store: Store, since start: Date) async
    -> UsageReport?
  {
    try? store.usageReport(since: start)
  }

  // Working out a proposal takes a moment and shutting a simulator down waits for a tool, so both
  // are kept off the main thread.

  @concurrent
  nonisolated private static func proposal(
    for subject: CleanupSubject, by proposer: CleanupProposer
  ) async -> CleanupProposal? {
    proposer.proposal(for: subject)
  }

  @concurrent
  nonisolated private static func shutDown(_ device: String) async -> Bool {
    SimulatorControl().shutDown(device: device)
  }
}
