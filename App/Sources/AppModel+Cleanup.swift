import AAMCleanup
import AAMCore
import AAMPlatform
import Foundation

// Cleanups: what a person has asked for, and what the rules have decided.

extension AppModel {
  // MARK: What a person has asked for

  /// Shows a proposal for a person to confirm. Nothing is ended by this.
  ///
  /// It is made from a look of its own. What the views show may be seconds old, and who is
  /// connected with whom is found out only when somebody needs to know.
  func propose(_ subject: CleanupSubject) {
    // The dialog hangs on the window, and the person may have asked in the menu bar.
    openWindow()
    Task {
      let sample = await look(.sockets)
      let proposal = await Self.proposal(for: subject, at: sample, requests: requests)
      // Another one may have opened meanwhile, and a person may be reading it.
      guard cleanup == nil else { return }
      let flow = CleanupFlow(subject: subject, proposal: proposal)
      cleanup = flow
      if let request = flow.settledRequest(at: mac.now()) { await record(request) }
    }
  }

  /// Carries out the Cleanup that is on show, or asks again when something has changed since. Call
  /// it only from the button a person confirms the Cleanup with.
  func carryOutCleanup() async {
    guard let shown = cleanup?.start(), let flow = cleanup else { return }
    let confirmed = await mac.control.confirm(shown, for: flow.subject) { detail in
      (await self.look(detail), await self.requests)
    }
    switch confirmed {
    case .asksAgain(let proposal):
      update(flow) { $0.askAgain(about: proposal) }
      try? await Task.sleep(for: CleanupFlow.pause)
      update(flow) { $0.unlock() }
    case .hasEnded:
      update(flow) { $0.markEnded() }
      if let request = shown.request { await record(request.done(at: mac.now(), with: nil)) }
    case .finished(let report):
      await conclude(flow, with: report)
    }
  }

  /// Closes the dialog and asks about what the ended processes have started meanwhile. It does not
  /// end without that.
  func proposeWhatStartedMeanwhile() {
    guard let started = cleanup?.report?.startedMeanwhile, !started.isEmpty else { return }
    cleanup = nil
    propose(.processes(started.map(\.id)))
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
    for subject: CleanupSubject, at sample: Sample, requests: [CleanupRequest]
  ) async -> CleanupProposal? {
    CleanupProposer(of: sample, requests: requests).proposal(for: subject)
  }

  // MARK: What became of it

  /// Tells what became of a Cleanup and writes it down. Then it measures the memory in use and does
  /// both again. What is written down first is there when the app quits meanwhile.
  private func conclude(_ flow: CleanupFlow, with report: CleanupReport) async {
    await tell(report, of: flow)
    try? await Task.sleep(for: CleanupReport.settling)
    let sample = await look()
    // More of it may have ended by now, and the dialog knows.
    var report = cleanup?.id == flow.id ? cleanup?.report ?? report : report
    report.follow(sample.observation.snapshot)
    report.usedAfter = sample.machine?.memory.used
    await tell(report, of: flow)
  }

  private func tell(_ report: CleanupReport, of flow: CleanupFlow) async {
    update(flow) { $0.finish(with: report) }
    if let entry = report.record(id: flow.id) { await record(entry) }
    if let request = report.request { await record(request) }
  }

  /// Goes on telling what became of the Cleanup on show: an application can still quit once the
  /// person has answered it.
  func followCleanup(in sample: Sample) {
    guard let flow = cleanup, var report = flow.report else { return }
    let hasMore = report.follow(sample.observation.snapshot)
    guard report != flow.report else { return }
    update(flow) { $0.finish(with: report) }
    if hasMore { Task { await conclude(flow, with: report) } }
  }

  /// Changes the Cleanup on show, unless the person has closed it or looks at another one.
  private func update(_ flow: CleanupFlow, _ work: (inout CleanupFlow) -> Void) {
    guard var current = cleanup, current.id == flow.id else { return }
    work(&current)
    cleanup = current
  }

  // MARK: What the rules have decided

  /// Carries out what the Cleanup rules have decided at a look, writes it down and tells the
  /// person.
  ///
  /// - Returns: Whether there was something to carry out.
  func carryOutOrder(of sample: Sample) async -> Bool {
    // The person's own Cleanup may be about the same processes, and they would count for both. The
    // rules decide again a minute later.
    guard cleanup?.stage != .running,
      let report = await mac.control.carryOutOrder(on: sample, of: mac.sampler, at: mac.now())
    else { return false }
    let entries = report.records(at: mac.now()) { UUID().uuidString }
    for entry in entries { await record(entry) }
    if let entry = entries.last, let text = report.text {
      mac.notifier.post(
        text, title: CleanupOrderReport.title, id: NotificationDestination.id(for: entry.id),
        opening: .cleanup)
    }
    lookSoon()
    return true
  }
}
