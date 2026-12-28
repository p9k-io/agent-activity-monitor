/// Tells what runs because launchd runs it in the background, from what launchd has said and from
/// the tree.
struct BackgroundWork {
  /// A process that launchd runs under a label.
  struct Job {
    let process: ProcessRecord
    let label: String
    /// Nil when no file describes it.
    let item: LaunchItem?

    /// Whether it is a simulator. Each has a label of its own for as long as it runs, and once it
    /// is shut down nothing starts it again.
    var isSimulator: Bool { label.hasPrefix("com.apple.CoreSimulator.SimDevice.") }
  }

  /// Whether launchd has a hand in something.
  enum Answer {
    case yes, no
    /// It has given no answer yet that is young enough to tell.
    case notYet
    /// It did not say what it runs for the whole Mac, and this may be a part of that.
    case nobodyKnows
  }

  let tree: ProcessTree
  let launch: LaunchState?

  /// The nearest process that launchd runs under a label: this one, or one above it.
  func job(around process: ProcessRecord) -> Job? {
    job(from: process) { _ in false }
  }

  /// The job a process does the work of. What hangs below a terminal is there because of the
  /// person who sits at it, although launchd may run the program that shows it.
  func job(of process: ProcessRecord) -> Job? {
    job(from: process, until: \.hasTerminal)
  }

  /// What launchd does when some processes end, for each of them that does the work of an item.
  func comebacks(of ending: [ProcessRecord]) -> [Comeback] {
    ending.compactMap { process in
      job(of: process).flatMap { $0.isSimulator ? nil : $0.comeback(of: process) }
    }
  }

  private func job(from process: ProcessRecord, until ends: (ProcessRecord) -> Bool) -> Job? {
    guard let launch else { return nil }
    for step in [process] + tree.ancestors(of: process.pid) {
      if let job = launch.job(step) { return Job(process: step, label: job.label, item: job.item) }
      guard !ends(step) else { return nil }
    }
    return nil
  }

  /// Whether launchd has a hand in a process that looks like nobody needs it: it runs the process
  /// or something above it, with no terminal in between where a person may sit.
  func isPartOfItem(_ process: ProcessRecord) -> Answer {
    var top = process
    for step in [process] + tree.ancestors(of: process.pid) {
      if launch?.label(of: step) != nil { return .yes }
      if step.parentPID == 1, isYoungerThanAnswer(step) { return .notYet }
      if step.hasTerminal { return .no }
      top = step
    }
    return mayBeDaemon(top, over: process) ? .nobodyKnows : .no
  }

  /// Whether launchd may run a process for the whole Mac and did not say so. It gives nothing the
  /// marker of a Session. Whoever runs under another account than what it has started did not get
  /// there by itself.
  private func mayBeDaemon(_ top: ProcessRecord, over process: ProcessRecord) -> Bool {
    guard let launch, launch.system == nil, top.parentPID == 1, top.markers.isEmpty
    else { return false }
    return launch.hasDaemonOfPerson || top.userID != process.userID
  }

  private func isYoungerThanAnswer(_ process: ProcessRecord) -> Bool {
    launch.map { process.startedAt > $0.readAt } ?? true
  }
}
