import Foundation

/// How the table of processes is sorted, by the column a person has clicked.
///
/// It goes by what the lines show, and lines that show the same are in the order of their process
/// identifiers. So an idle process stays where it is from one look to the next.
public struct ProcessOrder: SortComparator, Sendable {
  public typealias Compared = ProcessRow

  /// The app keeps by these names which columns a person wants to see.
  public enum Column: String, Sendable, CaseIterable {
    case name, verdict, cpu, memory, disk, idle, ports, belongsTo, pid
  }

  public let column: Column
  public var order: SortOrder

  /// The way a person looks for something first: names from A to Z, amounts from the largest.
  public init(by column: Column) {
    self.column = column
    order =
      switch column {
      case .cpu, .memory, .disk, .idle: .reverse
      case .name, .verdict, .ports, .belongsTo, .pid: .forward
      }
  }

  public func compare(_ lhs: ProcessRow, _ rhs: ProcessRow) -> ComparisonResult {
    let byColumn =
      switch column {
      case .name: compare(lhs.name, rhs.name, thenBy: lhs.detail ?? "", rhs.detail ?? "")
      case .verdict: compare(lhs.verdict.kind.rank, rhs.verdict.kind.rank)
      case .cpu: compare(lhs.cpuPercent, rhs.cpuPercent)
      case .memory: compare(lhs.memoryBytes, rhs.memoryBytes)
      case .disk: compare(lhs.diskPerSecond, rhs.diskPerSecond)
      case .idle: compare(lhs.idle.length, rhs.idle.length)
      case .ports: compare(lhs.ports.first, rhs.ports.first)
      case .belongsTo: compare(lhs.belongsTo, rhs.belongsTo)
      case .pid: compare(lhs.process.pid, rhs.process.pid)
      }
    return byColumn == .orderedSame
      ? Self.compare(lhs.process.pid, rhs.process.pid) : byColumn
  }

  private func compare<Value: Comparable>(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
    order == .forward ? Self.compare(lhs, rhs) : Self.compare(rhs, lhs)
  }

  /// What nobody knows, or what is not there, comes last whichever way it goes: it is not what a
  /// person looks for.
  private func compare<Value: Comparable>(_ lhs: Value?, _ rhs: Value?) -> ComparisonResult {
    guard let lhs, let rhs else {
      return lhs != nil ? .orderedAscending : rhs != nil ? .orderedDescending : .orderedSame
    }
    return compare(lhs, rhs)
  }

  /// Names the way the Finder sorts them.
  private func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
    order == .forward ? lhs.localizedStandardCompare(rhs) : rhs.localizedStandardCompare(lhs)
  }

  private func compare(
    _ lhs: String, _ rhs: String, thenBy left: String, _ right: String
  ) -> ComparisonResult {
    let first = compare(lhs, rhs)
    return first == .orderedSame ? compare(left, right) : first
  }

  private static func compare<Value: Comparable>(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
    lhs < rhs ? .orderedAscending : rhs < lhs ? .orderedDescending : .orderedSame
  }
}

extension Verdict.Kind {
  /// From what can go to what has to stay.
  fileprivate var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

extension IdleTime {
  /// Larger for whoever has done nothing for longer. The moment it began does not change, so two
  /// idle processes never trade places as they would when their minutes were compared.
  fileprivate var length: Double? {
    switch self {
    case .notWatched: nil
    case .busy: -.infinity
    case .idle(let since, _): -since.timeIntervalSinceReferenceDate
    }
  }
}
