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
  /// Nil for several things as well, when all that runs is slow already, and for a process without
  /// what it has started.
  public let slowDown: Choice?
  /// Those of its processes that a person has slowed down.
  public let slowed: [ProcessRecord.Key]
  /// The process to look at among all others: the one the rest of it hangs below, or, when there is
  /// no such process, the one that holds the most memory. Nil when none of it is there any more.
  public let shown: ProcessRecord.Key?
  /// Whether these are several things that only share a name. A person has to choose among them, as
  /// long as one of them can be ended.
  public let isSeveralThings: Bool
}

extension CleanupProposer {
  /// What a person can do with a Session, a group or a process right now.
  ///
  /// It works out a whole proposal, so ask when somebody opens the menu and not for every row.
  ///
  /// What a choice would touch decides whether it can be chosen, and not everything that shares the
  /// name: an application can quit also when a part of it runs as root.
  ///
  /// - Parameters:
  ///   - verdict: The one that is on show with it. When nothing of it may be touched, this says why.
  ///   - cannotRemember: Why nothing at all can be slowed down. Nil when it can.
  public func choices(
    for subject: CleanupSubject, verdict: Verdict? = nil, cannotRemember: String? = nil
  ) -> CleanupChoices {
    let thing = Thing(subject, reading: reading, groups: groups)
    let proposal = proposal(for: subject)
    let slowdown = slowdown(of: subject, as: proposal)
    let slowed = thing.processes.filter(facts.slowed.contains)
    let running = thing.processes.filter(runs)
    // Most things can be ended and slowed down, and then nobody has to find out why not.
    let mustStay =
      proposal?.canProceed == true && slowdown != nil
      ? nil : reasonToStay(running, asAskedIn: proposal, verdict)
    let isSeveral = proposal == nil && thing.goesByName && running.contains(where: mayTouch)

    let end = CleanupChoices.Choice(
      thing.word(for: proposal),
      obstacle: proposal?.canProceed == true
        ? nil
        : mustStay ?? thing.session?.cannotEndReason ?? thing.unknownDevice
          ?? CleanupFlow.endedText)
    let slowDown = CleanupChoices.Choice(
      "Slow Down",
      obstacle: slowdown != nil
        ? cannotRemember
        : mustStay ?? cannotRemember ?? thing.session?.cannotSlowDownReason
          ?? reasonToStayFast(running, whenSlow: slowed))
    let isSlow = !slowed.isEmpty && running.allSatisfy(facts.slowed.contains)
    return CleanupChoices(
      end: isSeveral ? nil : end,
      slowDown: isSeveral || isSlow || !thing.canBeSlow ? nil : slowDown, slowed: slowed,
      shown: shown(of: thing.processes, below: slowdown?.root ?? proposal?.asked.first),
      isSeveralThings: isSeveral)
  }

  /// Why nothing of something can be ended. Nil when a part of it can, and when none of it runs.
  ///
  /// When it is one thing, the process that is asked counts, whatever else could be ended.
  private func reasonToStay(
    _ running: [ProcessRecord.Key], asAskedIn proposal: CleanupProposal?, _ verdict: Verdict?
  ) -> String? {
    if let proposal, !proposal.canProceed { return proposal.asked.first.flatMap(reasonToStay) }
    if running.contains(where: mayTouch) { return nil }
    return verdict?.kind == .leaveIt ? verdict?.reason : running.first.flatMap(reasonToStay)
  }

  /// The words of the Verdict on a process that has to stay. The dialog about it says the same.
  private func reasonToStay(_ process: ProcessRecord.Key) -> String? {
    let proposal = proposal(for: .process(process, withWhatItStarted: true))
    return proposal?.canProceed == false ? proposal?.message : nil
  }

  /// Why the rest of something that is slow in part cannot be slowed down as well.
  private func reasonToStayFast(
    _ running: [ProcessRecord.Key], whenSlow slowed: [ProcessRecord.Key]
  ) -> String {
    guard !slowed.isEmpty else { return CleanupFlow.endedText }
    return running.contains { !facts.slowed.contains($0) && mayTouch($0) }
      ? "Its main process is slowed down already. Slow down the others one by one."
      : "Nothing else of it can be slowed down."
  }

  /// Whether a Cleanup may touch this very process. Whatever it may not touch cannot be slowed down
  /// either, and nothing of that is slow.
  private func mayTouch(_ process: ProcessRecord.Key) -> Bool {
    facts.slowed.contains(process)
      || slowdown(of: .process(process, withWhatItStarted: true)) != nil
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
