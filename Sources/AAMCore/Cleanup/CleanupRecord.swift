import Foundation

/// An entry of the journal: a Cleanup that was carried out, whoever has decided it.
public struct CleanupRecord: Sendable, Equatable, Identifiable, Codable {
  /// Who has decided it.
  public enum Cause: Sendable, Hashable {
    case person
    /// A person has switched on this rule.
    case rule(CleanupRule)
    /// A person has approved the Cleanup request with this identifier.
    case request(String)
  }

  /// More programs than this are not named.
  private static let mostPrograms = 20

  public let id: String
  public let at: Date
  public let cause: Cause
  /// How many findings, Sessions or trees have ended.
  public let things: Int
  /// The programs that have ended, by the names that may be stored. What held most memory comes
  /// first.
  public let programs: [String]
  public let outcome: CleanupRequest.Outcome
  /// The memory of the processes that have really ended.
  public let heldBytes: UInt64
  /// The memory in use on this Mac before and after. Nil when macOS did not say.
  public let usedBefore: UInt64?
  public let usedAfter: UInt64?

  public init(
    id: String, at: Date, cause: Cause, things: Int, programs: [String],
    outcome: CleanupRequest.Outcome, heldBytes: UInt64, usedBefore: UInt64?, usedAfter: UInt64?
  ) {
    self.id = id
    self.at = at
    self.cause = cause
    self.things = things
    self.programs = programs
    self.outcome = outcome
    self.heldBytes = heldBytes
    self.usedBefore = usedBefore
    self.usedAfter = usedAfter
  }

  /// - Parameter ended: The processes that have really ended, as they were before that.
  public init(
    id: String, at: Date, cause: Cause, things: Int, ended: [ProcessRecord],
    outcome: CleanupRequest.Outcome, usedBefore: UInt64?, usedAfter: UInt64?,
    catalog: ProgramCatalog = .standard
  ) {
    let held = Dictionary(
      ended.map { (catalog.program(of: $0).recordedName, $0.memoryBytes) }, uniquingKeysWith: +)
    let programs = held.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    self.init(
      id: id, at: at, cause: cause, things: things,
      programs: Array(programs.prefix(Self.mostPrograms)), outcome: outcome,
      heldBytes: held.values.reduce(0, +), usedBefore: usedBefore, usedAfter: usedAfter)
  }
}

extension [CleanupRecord] {
  /// Writes a Cleanup into a journal, which has the latest first. When it is there already there is
  /// more to say about it, and only that is kept.
  public mutating func write(_ record: CleanupRecord) {
    removeAll { $0.id == record.id }
    insert(record, at: firstIndex { $0.at <= record.at } ?? endIndex)
  }
}

/// Written as one word: `person`, `rule:leftovers`, `request:1a2b3c4d`.
extension CleanupRecord.Cause: RawRepresentable, Codable {
  public init?(rawValue: String) {
    let parts = rawValue.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
      .map(String.init)
    switch (parts[0], parts.dropFirst().first) {
    case ("person", nil): self = .person
    case ("rule", let name?):
      guard let rule = CleanupRule(rawValue: name) else { return nil }
      self = .rule(rule)
    case ("request", let id?): self = .request(id)
    default: return nil
    }
  }

  public var rawValue: String {
    switch self {
    case .person: "person"
    case .rule(let rule): "rule:\(rule.rawValue)"
    case .request(let id): "request:\(id)"
    }
  }
}

/// What several Cleanups come to.
public struct CleanupTotal: Sendable, Equatable {
  public let cleanups: Int
  /// The memory of all the processes that have ended.
  public let heldBytes: UInt64

  public init(cleanups: Int, heldBytes: UInt64) {
    self.cleanups = cleanups
    self.heldBytes = heldBytes
  }

  /// - Parameter start: What was before it does not count.
  public init(of records: [CleanupRecord], since start: Date) {
    let counted = records.filter { $0.at >= start }
    self.init(cleanups: counted.count, heldBytes: counted.reduce(0) { $0 + $1.heldBytes })
  }
}
