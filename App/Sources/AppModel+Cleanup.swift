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
    let id = flow.id
    let confirmed = await mac.control.confirm(shown, for: flow.subject) { detail in
      (await self.look(detail), await self.requests)
    }
    switch confirmed {
    case .asksAgain(let proposal):
      update(id) { $0.askAgain(about: proposal) }
      try? await Task.sleep(for: CleanupFlow.pause)
      update(id) { $0.unlock() }
    case .hasEnded:
      update(id) { $0.markEnded() }
      if let request = shown.request { await record(request.done(at: mac.now(), with: nil)) }
    case .finished(let report):
      followed.add(report, id: id)
      await conclude(id, with: report)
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
  private func conclude(_ id: CleanupFlow.ID, with report: CleanupReport) async {
    await tell(report, of: id)
    try? await Task.sleep(for: CleanupReport.settling)
    let sample = await look()
    // More of it may have ended by now.
    var report = report
    report.follow(sample.observation.snapshot)
    report.usedAfter = sample.machine?.memory.used
    followed.remember(usedAfter: report.usedAfter, of: id)
    await tell(report, of: id)
  }

  private func tell(_ report: CleanupReport, of id: CleanupFlow.ID) async {
    update(id) { $0.finish(with: report) }
    if let entry = report.record(id: id) { await record(entry) }
    if let request = report.request { await record(request) }
  }

  /// Goes on with the Cleanups that are over, whatever is on show: an application can still quit once
  /// the person has answered it, and a program can need longer than the app has waited for it.
  func followCleanups(in sample: Sample) async {
    let snapshot = sample.observation.snapshot
    if var flow = cleanup {
      flow.follow(snapshot)
      // A dialog is drawn again only when it has something else to say.
      if flow != cleanup { cleanup = flow }
    }
    let news = followed.follow(snapshot, besides: cleanup?.underWay ?? [])
    // They take a look of their own, and that comes after this one.
    for (id, report) in news.confirmed { Task { await conclude(id, with: report) } }
    for report in news.ordered { await tell(report) }
  }

  /// Changes the Cleanup on show, unless the person has closed it or looks at another one.
  private func update(_ id: CleanupFlow.ID, _ work: (inout CleanupFlow) -> Void) {
    guard var current = cleanup, current.id == id else { return }
    work(&current)
    cleanup = current
  }

  // MARK: What the rules have decided

  /// Carries out what the Cleanup rules have decided at a look, writes it down and tells the
  /// person. When they would not hear of it nothing ends, and the rules pause from then on.
  ///
  /// - Returns: Whether there was something to carry out.
  func carryOutOrder(of sample: Sample) async -> Bool {
    // The person's own Cleanup may be about the same processes, and they would count for both. The
    // rules decide again a minute later.
    guard cleanup?.stage != .running else { return false }
    let report = await mac.control.carryOutOrder(
      on: sample, of: mac.sampler, ifHeard: { await self.checkNotifications() },
      at: { @MainActor in self.mac.now() })
    guard let report else { return false }
    followed.add(report)
    await tell(report)
    lookSoon()
    return true
  }

  /// Writes down what the rules have cleaned up and tells the person. When there is more to say later
  /// on, that takes the place of both.
  private func tell(_ report: CleanupOrderReport) async {
    for entry in report.records { await record(entry) }
    guard let entry = report.entry, let text = report.text else { return }
    mac.notifier.post(
      text, title: CleanupOrderReport.title, id: NotificationDestination.id(for: entry),
      opening: .cleanup)
  }
}
