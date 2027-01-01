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
    var members: [ProcessRecord]
  }

  let id: String
  var title: String
  var message: String
  var means = CleanupProposal.Means.endProcesses
  var asked: [ProcessRecord.Key]
  var parts: [Part]
  var plan: CleanupPlan
  /// What was asked for and never got as far as the plan.
  var refused: [CleanupPlan.Refusal] = []
  /// What a person has read already that it ends, when they have just said yes to that.
  var wasOnShow: Set<ProcessRecord.Key> = []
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
  var isAboutFindings = false
}

/// The live Sessions a Cleanup has something to do with.
struct ConcernedSessions {
  /// Those that end, because each of their windows does. In the order their windows end in.
  let closing: [SessionInventory]
  /// Those that may end, because what their windows run in does. A Cleanup does not end these, and
  /// that is no promise: a terminal closes with everything in it.
  let mayEnd: [SessionInventory]
  /// Those that lose a window and go on in another one.
  let losingWindow: [SessionInventory]
  /// Those that may lose one because of what it runs in, and go on in another one.
  let mayLoseWindow: [SessionInventory]
  /// Those that go on, although something they have started ends.
  let losingProcess: [SessionInventory]

  private let ending: Set<ProcessRecord.Key>

  init(_ plan: CleanupPlan, in look: LookIndex) {
    let order = Dictionary(
      plan.ending.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { first, _ in first })
    let engines = look.engines(startedBy: Set(plan.ending.map(\.pid))).map(\.root)
    let around = Set(order.keys).union(engines)
    var closing: [(order: Int, group: SessionInventory)] = []
    var mayEnd: [SessionInventory] = []
    var losingWindow: [SessionInventory] = []
    var mayLoseWindow: [SessionInventory] = []
    var losingProcess: [SessionInventory] = []
    for group in look.groups {
      let windows = group.session.windows.filter { look.running($0)?.isZombie == false }
      let places = windows.compactMap { order[$0] }
      let loose = windows.count { window in
        order[window] == nil
          && look.surroundings(of: window.pid).contains { around.contains($0.key) }
      }
      if let first = places.min(), places.count == windows.count {
        closing.append((first, group))
      } else if loose > 0, places.count + loose == windows.count {
        mayEnd.append(group)
      } else if !places.isEmpty {
        losingWindow.append(group)
      } else if loose > 0 {
        mayLoseWindow.append(group)
      } else if group.processes.contains(where: { order[$0.process.key] != nil }) {
        losingProcess.append(group)
      }
    }
    self.closing = closing.sorted { $0.order < $1.order }.map(\.group)
    self.mayEnd = mayEnd
    self.losingWindow = losingWindow
    self.mayLoseWindow = mayLoseWindow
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
