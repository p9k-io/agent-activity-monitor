import Foundation

/// What became of a Cleanup the rules have decided.
public struct CleanupOrderReport: Sendable, Equatable {
  /// What one of the rules has cleaned up.
  private struct Part: Equatable {
    let rule: CleanupRule
    /// How many of its findings are gone. One of which something still runs is not.
    var things = 0
    /// Its processes that have exited, as they were at the look that gave the order.
    var ended: [ProcessRecord] = []
    /// Whether all of them were part of something that is gone.
    var isWhole = true
    var outcome = CleanupRequest.Outcome(ended: 0, endedByForce: 0, survived: 0, refused: 0)
  }

  /// What the message about it is headed.
  public static let title = "Cleaned up"

  /// One for each rule that has found something, in the order the rules have.
  private let parts: [Part]

  /// - Parameters:
  ///   - tree: That of the look the order was given at.
  ///   - planner: The one that decides what goes with a finding.
  ///   - refused: What nobody touched after all, with the reason.
  public init(
    of order: AutomaticCleanup.Order, in tree: ProcessTree, planner: CleanupPlanner,
    ended: [ProcessRecord.Key], survived: [ProcessRecord.Key], refused: [CleanupPlan.Refusal]
  ) {
    let ended = Set(ended)
    let survived = Set(survived)
    let leftAlone = Set(refused.filter { !$0.reason.isOver }.map(\.process))

    let findings = CleanupRule.allCases.flatMap { rule in
      (order.findings[rule] ?? []).map { (rule: rule, finding: $0) }
    }
    // What a finding takes along can be a finding of the other rule. A process counts for the one
    // that names it, or else for the one that names the nearest process above it.
    let namedBy = Dictionary(
      findings.enumerated().flatMap { place, one in one.finding.processes.map { ($0, place) } },
      uniquingKeysWith: { first, _ in first })
    let processes = Dictionary(grouping: order.targets) { process in
      ([process] + tree.ancestors(of: process.pid)).lazy.compactMap { namedBy[$0.key] }.first
    }

    var parts = CleanupRule.allCases.filter { order.findings[$0] != nil }.map { Part(rule: $0) }
    for (place, one) in findings.enumerated() {
      guard let index = parts.firstIndex(where: { $0.rule == one.rule }) else { continue }
      let own = processes[place] ?? []
      let gone = own.filter { ended.contains($0.key) }
      let members = Set(
        planner.plan(for: one.finding.processes, in: tree).ending.map(\.key))
      let isGone = members.isDisjoint(with: survived) && members.isDisjoint(with: leftAlone)
      parts[index].ended += gone
      if !gone.isEmpty {
        if isGone { parts[index].things += 1 } else { parts[index].isWhole = false }
      }
      parts[index].outcome.ended += gone.count
      parts[index].outcome.survived += own.count { survived.contains($0.key) }
      parts[index].outcome.refused += own.count { leftAlone.contains($0.key) }
    }
    self.parts = parts
  }

  // MARK: Writing it down

  /// The entries for the journal, one for each rule that has ended something. The memory in use on
  /// the Mac is not measured for them.
  ///
  /// - Parameters:
  ///   - date: When it was over.
  ///   - makeID: Gives each of them its identifier.
  public func records(at date: Date, id makeID: () -> CleanupRecord.ID) -> [CleanupRecord] {
    parts.filter { !$0.ended.isEmpty }.map { part in
      CleanupRecord(
        id: makeID(), at: date, cause: .rule(part.rule), things: part.things,
        ended: part.ended, outcome: part.outcome, usedBefore: nil, usedAfter: nil)
    }
  }

  // MARK: What a person is told

  /// What has ended and what has not, for all the rules together. Nil when nothing has ended.
  public var text: String? {
    let outcome = parts.reduce(
      into: CleanupRequest.Outcome(ended: 0, endedByForce: 0, survived: 0, refused: 0)
    ) { all, part in
      all.ended += part.outcome.ended
      all.survived += part.outcome.survived
      all.refused += part.outcome.refused
    }
    guard outcome.ended > 0 else { return nil }
    let gone = parts.filter { $0.things > 0 }
    let things = gone.reduce(0) { $0 + $1.things }
    guard things > 0 else { return outcome.text }
    let held = parts.flatMap(\.ended).reduce(0) { $0 + $1.memoryBytes }
    let sentences =
      [
        CleanupWording.gone(
          gone.map { $0.rule.name(of: $0.things) }.joined(separator: " and "),
          CleanupWording.processes(outcome.ended), held: held,
          isOne: things == 1 && parts.allSatisfy(\.isWhole), isSingular: things == 1)
      ] + CleanupWording.left(running: outcome.survived, alone: outcome.refused)
    return sentences.joined(separator: " ")
  }
}

extension CleanupRule {
  /// So many of what it finds, as they are called in a sentence.
  fileprivate func name(of count: Int) -> String {
    switch self {
    case .leftovers:
      count == 1 ? "1 leftover of an ended Session" : "\(count) leftovers of ended Sessions"
    case .idleDevServers: count == 1 ? "1 dev server" : "\(count) dev servers"
    }
  }
}
