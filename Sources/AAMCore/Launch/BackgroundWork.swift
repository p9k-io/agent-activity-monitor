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

  /// Whether launchd has a hand in something.
  enum Answer {
    case yes, no
    /// It has given no answer yet that is young enough to tell.
    case notYet
    /// It runs something it does not tell about, and nobody can tell what that is.
    case nobodyKnows
  }

  let tree: ProcessTree
  let launch: LaunchState?
  /// Whether an item may run of which nobody can tell which process it is.
  private let hasHiddenItem: Bool

  init(tree: ProcessTree, launch: LaunchState?) {
    self.tree = tree
    self.launch = launch
    hasHiddenItem =
      launch?.personal.contains { item in !tree.processes.contains(where: item.hasStarted) }
      ?? false
  }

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

  /// Whether launchd has a hand in a process that looks like nobody needs it: it has a label, or
  /// it has no terminal and something above it has a label.
  func isPartOfItem(_ process: ProcessRecord) -> Answer {
    for step in [process] + (process.hasTerminal ? [] : tree.ancestors(of: process.pid)) {
      if launch?.label(of: step) != nil { return .yes }
      guard step.parentPID == 1 else { continue }
      if isYoungerThanAnswer(step) { return .notYet }
      // launchd gives nothing a terminal, and nothing the marker of a Session.
      if hasHiddenItem, !step.hasTerminal, step.markers.isEmpty { return .nobodyKnows }
    }
    return .no
  }

  private func isYoungerThanAnswer(_ process: ProcessRecord) -> Bool {
    launch.map { process.startedAt > $0.readAt } ?? true
  }
}
