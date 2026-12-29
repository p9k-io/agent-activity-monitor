/// What a person can do with something that is on show: what its menu offers, and why it does not
/// offer the rest.
public struct CleanupChoices: Sendable, Equatable {
  /// One thing a person can choose.
  public struct Choice: Sendable, Equatable {
    public let title: String
    /// Why nobody can choose it right now, as a sentence. Nil when it can be chosen.
    public let obstacle: String?

    public init(_ title: String, obstacle: String? = nil) {
      self.title = title
      self.obstacle = obstacle
    }

    /// The obstacle in short lines, because a menu is as wide as its longest one.
    public var obstacleLines: [String] {
      var lines: [String] = []
      for word in (obstacle ?? "").split(separator: " ") {
        if let last = lines.last, last.count + 1 + word.count <= Self.lineLength {
          lines[lines.count - 1] += " " + word
        } else {
          lines.append(String(word))
        }
      }
      return lines
    }

    private static let lineLength = 48
  }

  /// What slowing something down does, for whoever points at it.
  public static let slowDownHelp =
    "Runs it on the efficiency cores and holds back its disk and network use until you give it "
    + "full speed again."
  /// The same for giving it back.
  public static let fullSpeedHelp =
    "Gives it full speed again, with everything that was slowed down together with it."

  /// What ends it, by the word for what would happen. Nil for several things.
  public let end: Choice?
  /// Nil for several things as well, for what is slow already, and for a process without what it
  /// has started.
  public let slowDown: Choice?
  /// Those of its processes that a person has slowed down.
  public let slowed: [ProcessRecord.Key]
  /// The process to look at among all others: the one the rest of it hangs below, or, when there is
  /// no such process, the one that holds the most memory. Nil when none of it is there any more.
  public let shown: ProcessRecord.Key?
  /// Whether these are several things that only share a name. A person has to choose among them.
  public let isSeveralThings: Bool
}

extension CleanupProposer {
  /// What a person can do with a Session, a group or a process right now.
  ///
  /// It works out a whole proposal, so ask when somebody opens the menu and not for every row.
  ///
  /// - Parameters:
  ///   - verdict: The one that is on show with it. What has to stay can be neither ended nor slowed
  ///     down, and this says why.
  ///   - cannotRemember: Why nothing at all can be slowed down. Nil when it can.
  public func choices(
    for subject: CleanupSubject, verdict: Verdict? = nil, cannotRemember: String? = nil
  ) -> CleanupChoices {
    let thing = Thing(subject, reading: reading, groups: groups)
    let proposal = proposal(for: subject)
    let slowdown = slowdown(of: subject, as: proposal)
    let slowed = thing.processes.filter(facts.slowed.contains)
    let root = slowdown?.root ?? proposal?.asked.first
    let mustStay = verdict?.kind == .leaveIt ? verdict?.reason : nil
    let isSeveral =
      mustStay == nil && proposal == nil && thing.goesByName
      && thing.processes.contains(where: runs)

    // Whoever has looked for the words of the Verdict has them. These are for whoever has none.
    let refusal =
      proposal.map { proposal in
        proposal.canProceed ? nil : proposal.refused.first?.reason.explanation.asSentence
      } ?? CleanupFlow.endedText
    let end = CleanupChoices.Choice(
      thing.word(for: proposal),
      obstacle: mustStay ?? thing.session?.cannotEndReason ?? thing.unknownDevice ?? refusal)
    let slowDown = CleanupChoices.Choice(
      "Slow Down",
      obstacle: mustStay ?? cannotRemember ?? thing.session?.cannotSlowDownReason
        ?? (slowdown == nil ? refusal ?? CleanupFlow.endedText : nil))
    return CleanupChoices(
      end: isSeveral ? nil : end,
      slowDown: isSeveral || !slowed.isEmpty || !thing.canBeSlow ? nil : slowDown,
      slowed: slowed, shown: shown(of: thing.processes, below: root), isSeveralThings: isSeveral)
  }

  private func shown(
    of processes: [ProcessRecord.Key], below root: ProcessRecord.Key?
  ) -> ProcessRecord.Key? {
    if let root, processes.contains(root) { return root }
    return processes.lazy.compactMap { key in
      reading.tree.process(key.pid).flatMap { $0.key == key ? $0 : nil }
    }.max { $0.memoryBytes < $1.memoryBytes }?.key
  }
}

/// What a person has asked about, as the look knows it.
private struct Thing {
  let subject: CleanupSubject
  var group: LoadGroup.Kind?
  var session: Session?
  var processes: [ProcessRecord.Key] = []

  init(_ subject: CleanupSubject, reading: Reading, groups: [LoadGroup]) {
    self.subject = subject
    switch subject {
    case .process(let key, _): processes = [key]
    case .session(let id): find(id, in: reading)
    case .group(let id):
      guard let found = groups.first(where: { $0.id == id }) else { return }
      group = found.kind
      processes = found.processes
      if case .session(let id) = found.kind { find(id, in: reading) }
    case .processes, .findings, .request: break
    }
  }

  private mutating func find(_ id: SessionID, in reading: Reading) {
    let found = reading.inventory.projects.lazy.flatMap(\.sessions).first { $0.id == id }
    session = found?.session
    processes = found?.processes.map(\.id) ?? []
  }

  /// Whether it is a program, of which several can have nothing to do with each other.
  var goesByName: Bool { group == .application || group == .program }

  /// Whether anybody can slow it down as one thing.
  var canBeSlow: Bool {
    switch subject {
    case .process(_, let withWhatItStarted): withWhatItStarted
    case .session, .group: true
    case .processes, .findings, .request: false
    }
  }

  /// Why a simulator cannot be shut down.
  var unknownDevice: String? {
    group == .simulator(device: nil) ? "Which simulator it is cannot be told." : nil
  }

  /// What ending it is called.
  func word(for proposal: CleanupProposal?) -> String {
    switch (subject, group) {
    case (.session, _), (_, .session): return "End Session…"
    case (_, .simulator): return "Shut Down…"
    default: break
    }
    guard let proposal, proposal.canProceed else {
      return group == .application ? "Quit…" : "End…"
    }
    return !proposal.applications.isEmpty && proposal.applications == proposal.asked
      ? "Quit…" : "End…"
  }
}
