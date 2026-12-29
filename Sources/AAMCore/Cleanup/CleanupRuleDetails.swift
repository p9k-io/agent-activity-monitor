import Foundation

/// What stands below the switch of a Cleanup rule that is on: what it leaves to the person and why,
/// or when it last had something to clean up.
public struct CleanupRuleDetails: Sendable, Equatable {
  /// Something the rule leaves alone.
  public struct Line: Sendable, Equatable, Identifiable {
    public let id: StaleFinding.ID
    /// With the reason a person should know most: `vite in storefront: Example Browser is connected
    /// to it.`
    public let text: String
    /// The same with all the other reasons, each in a line of its own.
    public let help: String

    init(_ held: AutomaticCleanup.Held) {
      let finding = held.finding
      let place = finding.project.map { " in \($0.name)" } ?? ""
      let reasons = held.obstacles.map(\.text)
      id = finding.id
      text = "\(finding.title)\(place): \(reasons.first ?? "")"
      help = ([text] + reasons.dropFirst()).joined(separator: "\n")
    }
  }

  /// More than these are not listed until a person asks for them.
  private static let most = 5

  /// What holds most memory.
  public let lines: [Line]
  /// Everything else.
  public let more: [Line]
  /// Stands where there is no line. Nil when there is one, and when nobody can say that there is
  /// nothing to clean up.
  public let emptyText: String?

  /// `and 4 more`. Nil when all of them are listed.
  public var moreText: String? { more.isEmpty ? nil : "and \(more.count) more" }

  /// - Parameters:
  ///   - held: What all the rules leave alone, as the last look has found it.
  ///   - journal: The latest entry first.
  ///   - isPaused: Whether no rule ends anything. What it would end otherwise is nothing it leaves,
  ///     so it is not in `held`.
  ///   - hasLooked: Whether that look knew that the rule is on.
  public init(
    of rule: CleanupRule, held: [AutomaticCleanup.Held], journal: [CleanupRecord],
    isPaused: Bool, hasLooked: Bool, now: Date, calendar: Calendar = .current,
    locale: Locale = .current
  ) {
    let all = held.filter { $0.rule == rule }.largestFirst(by: \.finding).map(Line.init)
    lines = Array(all.prefix(Self.most))
    more = Array(all.dropFirst(Self.most))
    guard all.isEmpty, !isPaused else {
      emptyText = nil
      return
    }
    guard hasLooked else {
      emptyText = "Looking…"
      return
    }
    let last = journal.first { $0.cause == .rule(rule) }.map {
      " Last time: "
        + Format.dayAndTime($0.at, now: now, calendar: calendar, locale: locale)
        + ", \($0.thingsText)."
    }
    emptyText = "Nothing to clean up." + (last ?? "")
  }
}
