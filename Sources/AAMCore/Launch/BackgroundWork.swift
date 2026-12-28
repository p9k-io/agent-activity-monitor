/// Tells what runs because launchd runs it in the background, from what launchd has said and from
/// the tree.
struct BackgroundWork {
  /// A process that launchd runs under a label.
  struct Job {
    let process: ProcessRecord
    let label: String
    /// Nil when no file describes it.
    let item: LaunchItem?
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

  private func job(from process: ProcessRecord, until ends: (ProcessRecord) -> Bool) -> Job? {
    guard let launch else { return nil }
    if let label = launch.label(of: process) {
      return Job(process: process, label: label, item: launch.items[label])
    }
    guard !ends(process) else { return nil }
    for ancestor in tree.ancestors(of: process.pid) {
      if let label = launch.label(of: ancestor) {
        return Job(process: ancestor, label: label, item: launch.items[label])
      }
      guard !ends(ancestor) else { return nil }
    }
    return nil
  }

  /// Whether launchd may have a hand in a process that looks like nobody needs it: it has a label,
  /// or it has no terminal and something above it has a label.
  ///
  /// Nil when nobody can tell: launchd has given no answer, or the process or what started it is
  /// younger than the answer.
  func isPartOfItem(_ process: ProcessRecord) -> Bool? {
    if launch?.label(of: process) != nil { return true }
    if process.parentPID == 1, isYoungerThanAnswer(process) { return nil }
    if process.hasTerminal { return false }
    for ancestor in tree.ancestors(of: process.pid) {
      if launch?.label(of: ancestor) != nil { return true }
      if ancestor.parentPID == 1, isYoungerThanAnswer(ancestor) { return nil }
    }
    return false
  }

  private func isYoungerThanAnswer(_ process: ProcessRecord) -> Bool {
    launch.map { process.startedAt > $0.readAt } ?? true
  }
}
