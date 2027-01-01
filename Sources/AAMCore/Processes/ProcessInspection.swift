import Foundation

/// What there is to see about the process a person has chosen, and what they can do about it.
///
/// It is worked out once for each look: what can be done takes a whole proposal to tell.
public struct ProcessInspection: Sendable, Equatable {
  public let process: ProcessRecord.Key
  /// Nil when it had ended before anybody saw it.
  public let profile: ProcessProfile?
  public let facts: [ProcessFact]
  /// Nil when there is nothing to choose: what has to stay cannot be ended, and its Verdict says
  /// why.
  public private(set) var choices: ProcessChoices?
  /// Whether it has ended. What is told about it was true when it was seen last.
  public private(set) var hasEnded = false

  /// - Parameters:
  ///   - process: The one that is chosen.
  ///   - profiles: Every process of the look.
  ///   - proposer: Knows what the look found, and words what can be done about it.
  ///   - cannotRemember: Why nothing at all can be slowed down. Nil when it can.
  ///   - home: The home folder of the person, for short paths.
  ///   - signature: Who signed its program, when somebody has found that out since the look.
  ///   - last: What was on show until now, about this process or another one. What was found out about
  ///     its program stays until a look knows it as well.
  public init(
    of process: ProcessRecord.Key, among profiles: [ProcessProfile], by proposer: CleanupProposer,
    cannotRemember: String? = nil, home: String? = nil, signature: CodeSignature? = nil,
    after last: ProcessInspection? = nil, calendar: Calendar = .current, locale: Locale = .current
  ) {
    let last = last?.process == process ? last : nil
    if var profile = profiles.first(where: { $0.id == process }) {
      profile.signature = profile.signature ?? signature ?? last?.profile?.signature
      self.process = process
      self.profile = profile
      facts = profile.facts(
        among: profiles, in: proposer.reading.tree, now: proposer.reading.snapshot.takenAt,
        home: home, isReadingSignatures: true, calendar: calendar, locale: locale)
      choices = proposer.choices(for: profile, cannotRemember: cannotRemember)
    } else {
      self.process = process
      profile = last?.profile
      facts = last?.facts ?? []
      choices = nil
      hasEnded = true
    }
  }

  /// Whether nobody has read yet who signed its program, although it is known where that lies.
  public var needsSignature: Bool {
    guard let profile, !hasEnded else { return false }
    return profile.signature == nil && profile.process.executablePath.hasPrefix("/")
  }

  /// Whether the person can switch it off in System Settings, among what starts by itself.
  public var isInLoginItems: Bool {
    !hasEnded && profile?.launchItem != nil && profile?.verdict.command != nil
  }
}

/// What a person can do about one process.
public struct ProcessChoices: Sendable, Equatable {
  /// What there is for it with everything it has started.
  public let whole: CleanupChoices
  /// Ends the process and leaves running what it has started. Nil when that comes to the same, and
  /// for a virtual machine, whose application ends instead.
  public let endOnlyThis: CleanupChoices.Choice?

  /// Why some of it cannot be chosen, each reason once. A person sees a grey button, and nobody
  /// looks for a help on it.
  public var obstacles: [String] {
    var obstacles: [String] = []
    for choice in [whole.end, endOnlyThis, whole.slowDown] {
      if let obstacle = choice?.obstacle, !obstacles.contains(obstacle) {
        obstacles.append(obstacle)
      }
    }
    return obstacles
  }
}

extension CleanupProposer {
  /// What a person can do about a process right now. Nil for what has to stay.
  ///
  /// It works out up to two whole proposals, so ask when somebody opens a menu and not for every
  /// row.
  ///
  /// - Parameter cannotRemember: Why nothing at all can be slowed down. Nil when it can.
  public func choices(for process: ProcessProfile, cannotRemember: String?) -> ProcessChoices? {
    guard process.verdict.kind != .leaveIt else { return nil }
    return ProcessChoices(
      whole: choices(
        for: .process(process.id, withWhatItStarted: true), verdict: process.verdict,
        cannotRemember: cannotRemember),
      endOnlyThis: hasStartedSomething(process.process) ? endOnlyThis(process.id) : nil)
  }

  /// Whether something a process has started still runs.
  private func hasStartedSomething(_ process: ProcessRecord) -> Bool {
    reading.tree.descendants(of: process.pid).contains { !$0.isZombie }
  }

  private func endOnlyThis(_ process: ProcessRecord.Key) -> CleanupChoices.Choice? {
    // Nothing is proposed for a virtual machine that is to end alone.
    guard let proposal = proposal(for: .process(process, withWhatItStarted: false)) else {
      return nil
    }
    return CleanupChoices.Choice(
      "End Only This…",
      obstacle: proposal.canProceed
        ? nil : proposal.refused.first?.reason.explanation.asSentence)
  }
}
