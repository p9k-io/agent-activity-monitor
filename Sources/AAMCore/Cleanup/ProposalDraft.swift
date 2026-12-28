/// A proposal before it is known what a person has to be told about it.
struct ProposalDraft {
  /// One of the things a person asked for.
  struct Part {
    /// Why it was asked for.
    enum Cause {
      /// Somebody has chosen it.
      case choice
      /// It is Stale.
      case stale
      /// It was Stale when a person saw it, and is not any more.
      case noLongerStale
    }

    var cause = Cause.choice
    /// Tells it from the others in the keys of cautions. It stays the same while a dialog is open.
    let key: String
    /// What a person knows it by.
    let name: String
    /// The processes asked for, without those another one of them would take along.
    let tops: [ProcessRecord]
    /// Everything of it that would end.
    let members: [ProcessRecord]
  }

  let id: String
  var title: String
  var message: String
  var means = CleanupProposal.Means.endProcesses
  var asked: [ProcessRecord.Key]
  var parts: [Part]
  let plan: CleanupPlan
  /// What was asked for and never got as far as the plan.
  var refused: [CleanupPlan.Refusal] = []
  /// The Sessions a person asked for by name. That these end is no news.
  var namedSessions: Set<SessionID> = []
  /// The application the title is about.
  var namedApplication: ProcessRecord.Key?
  /// The engine a person asked for, and whether what it runs ends with it.
  var engine: (Engine, endsWithTools: Bool)?
  var request: CleanupRequest?
  /// What the system runs for somebody, when a person asked for that.
  var group: LoadGroup.Kind?

  /// Whether a person asked for what is Stale, and not for some processes.
  var isAboutFindings: Bool { parts.contains { $0.cause != .choice } }
}

/// The live Sessions a Cleanup has something to do with.
struct ConcernedSessions {
  /// Those that end, because each of their windows does. In the order their windows end in.
  let closing: [SessionInventory]
  /// Those that lose a window and go on in another one.
  let losingWindow: [SessionInventory]
  /// Those that go on, although something they have started ends.
  let losingProcess: [SessionInventory]

  private let ending: Set<ProcessRecord.Key>

  init(_ plan: CleanupPlan, in look: LookIndex) {
    let order = Dictionary(
      plan.ending.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { first, _ in first })
    var closing: [(order: Int, group: SessionInventory)] = []
    var losingWindow: [SessionInventory] = []
    var losingProcess: [SessionInventory] = []
    for group in look.groups {
      let windows = group.session.windows.filter { look.running($0)?.isZombie == false }
      let places = windows.compactMap { order[$0] }
      if let first = places.min() {
        if places.count == windows.count {
          closing.append((first, group))
        } else {
          losingWindow.append(group)
        }
      } else if group.processes.contains(where: { order[$0.process.key] != nil }) {
        losingProcess.append(group)
      }
    }
    self.closing = closing.sorted { $0.order < $1.order }.map(\.group)
    self.losingWindow = losingWindow
    self.losingProcess = losingProcess
    ending = Set(order.keys)
  }

  /// What of a Session goes on when the Cleanup is over.
  func goingOn(_ group: SessionInventory) -> [ProcessRecord] {
    group.processes.map(\.process).filter { !$0.isZombie && !ending.contains($0.key) }
  }
}

/// Names in a row, the way a sentence takes them: `vite, vitest and 2 more`.
enum Listing {
  /// - Parameters:
  ///   - names: Those to be told, from the one that says most.
  ///   - count: How many things there are. What is not named is counted.
  static func text(_ names: some Collection<String>, of count: Int) -> String {
    let rest = count - names.count
    let parts = names + (rest > 0 ? ["\(rest) more"] : [])
    guard parts.count > 1, let last = parts.last else { return parts.first ?? "" }
    return "\(parts.dropLast().joined(separator: ", ")) and \(last)"
  }
}
