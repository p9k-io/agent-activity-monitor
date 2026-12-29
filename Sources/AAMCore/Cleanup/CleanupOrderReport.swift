import Foundation

/// What became of a Cleanup the rules have decided.
public struct CleanupOrderReport: Sendable, Equatable, FinishedCleanup {
  /// Something the rules have found.
  private struct Found: Equatable {
    let rule: CleanupRule
    /// Its processes that count for this rule, as they were at the look that gave the order.
    let own: [ProcessRecord]
    /// Everything that ends with it.
    let members: Set<ProcessRecord.Key>
  }

  /// What one of the rules has cleaned up.
  private struct Part {
    let rule: CleanupRule
    /// How many of its findings are gone. One of which something still runs is not.
    var things = 0
    /// Its processes that have exited.
    var ended: [ProcessRecord] = []
    /// Whether all of them were part of something that is gone.
    var isWhole = true
    var outcome = CleanupRequest.Outcome(ended: 0, endedByForce: 0, survived: 0, refused: 0)
  }

  /// What the message about it is headed.
  public static let title = "Cleaned up"

  /// When it was over.
  public let endedAt: Date
  /// The entry of the journal that a message about it leads to. It stays the same when there is more
  /// to tell, so that the next message replaces the one before. Nil when nothing has ended.
  public private(set) var entry: CleanupRecord.ID?

  private let found: [Found]
  /// One entry for each rule that has found something.
  private let ids: [CleanupRule: CleanupRecord.ID]
  private let leftAlone: Set<ProcessRecord.Key>
  var exits: CleanupExits

  /// - Parameters:
  ///   - tree: That of the look the order was given at.
  ///   - planner: The one that decides what goes with a finding.
  ///   - refused: What nobody touched after all, with the reason.
  ///   - date: When it was over.
  ///   - makeID: Gives each entry of the journal its identifier.
  public init(
    of order: AutomaticCleanup.Order, in tree: ProcessTree, planner: CleanupPlanner,
    ended: [ProcessRecord.Key], survived: [ProcessRecord.Key], refused: [CleanupPlan.Refusal],
    at date: Date, id makeID: () -> CleanupRecord.ID = { UUID().uuidString }
  ) {
    endedAt = date
    exits = CleanupExits(exited: Set(ended), running: Set(survived))
    leftAlone = Set(refused.filter { !$0.reason.isOver }.map(\.process))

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
    found = findings.enumerated().map { place, one in
      Found(
        rule: one.rule, own: processes[place] ?? [],
        members: Set(planner.plan(for: one.finding.processes, in: tree).ending.map(\.key)))
    }
    var ids: [CleanupRule: CleanupRecord.ID] = [:]
    for rule in CleanupRule.allCases where order.findings[rule] != nil { ids[rule] = makeID() }
    self.ids = ids
    entry = records.last?.id
  }

  /// Goes by what runs now. What did not exit in time can still do so.
  ///
  /// - Parameter others: What another Cleanup is ending right now.
  /// - Returns: Whether more has exited, so that there is more to tell and to write down.
  @discardableResult
  public mutating func follow(
    _ snapshot: Snapshot, besides others: Set<ProcessRecord.Key> = []
  ) -> Bool {
    guard let still = snapshot.stillRunning, exits.follow(still, besides: others)
    else { return false }
    entry = entry ?? records.last?.id
    return true
  }

  /// One for each rule that has found something, in the order the rules have.
  private var parts: [Part] {
    CleanupRule.allCases.filter { ids[$0] != nil }.map { rule in
      var part = Part(rule: rule)
      for one in found where one.rule == rule {
        let gone = one.own.filter { exits.exited.contains($0.key) }
        let isGone =
          one.members.isDisjoint(with: exits.running) && one.members.isDisjoint(with: leftAlone)
        part.ended += gone
        if !gone.isEmpty {
          if isGone { part.things += 1 } else { part.isWhole = false }
        }
        part.outcome.ended += gone.count
        part.outcome.survived += one.own.count { exits.running.contains($0.key) }
        part.outcome.refused += one.own.count { leftAlone.contains($0.key) }
      }
      return part
    }
  }

  // MARK: Writing it down

  /// The entries for the journal, one for each rule that has ended something. The memory in use on
  /// the Mac is not measured for them.
  public var records: [CleanupRecord] {
    parts.compactMap { part in
      guard !part.ended.isEmpty, let id = ids[part.rule] else { return nil }
      return CleanupRecord(
        id: id, at: endedAt, cause: .rule(part.rule), things: part.things, ended: part.ended,
        outcome: part.outcome, usedBefore: nil, usedAfter: nil)
    }
  }

  // MARK: What a person is told

  /// What has ended and what has not, for all the rules together. Nil when nothing has ended.
  public var text: String? {
    let parts = parts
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
    let held = parts.flatMap(\.ended).reduce(0) { $0 + $1.memoryBytes }
    let first =
      things == 0
      ? CleanupWording.ended(outcome, held: held)
      : CleanupWording.gone(
        gone.map { $0.rule.name(of: $0.things) }.joined(separator: " and "),
        Format.processes(outcome.ended), held: held,
        isOne: things == 1 && parts.allSatisfy(\.isWhole), isSingular: things == 1)
    return
      ([first] + CleanupWording.left(running: outcome.survived, alone: outcome.refused))
      .joined(separator: " ")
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
