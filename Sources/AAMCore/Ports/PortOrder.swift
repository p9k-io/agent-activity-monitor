import Foundation

/// How the table of ports is sorted, by the column a person has clicked.
///
/// Lines that show the same are in the order of their ports, so a line stays where it is from one
/// look to the next.
public struct PortOrder: SortComparator, Sendable {
  public typealias Compared = PortRow

  public enum Column: Sendable, CaseIterable {
    case port, program, belongsTo, reach, connected, idle, pid
  }

  public let column: Column
  public var order: SortOrder

  /// The way a person looks for something first: numbers and names from the lowest, and what they
  /// may want to do something about from the most.
  public init(by column: Column) {
    self.column = column
    order =
      switch column {
      case .port, .program, .belongsTo, .pid: .forward
      case .reach, .connected, .idle: .reverse
      }
  }

  public func compare(_ lhs: PortRow, _ rhs: PortRow) -> ComparisonResult {
    let results = [
      byColumn(lhs, rhs),
      ComparableComparator().compare(lhs.id.port, rhs.id.port),
      ComparableComparator().compare(lhs.id.pid, rhs.id.pid),
    ]
    return results.first { $0 != .orderedSame } ?? .orderedSame
  }

  private func byColumn(_ lhs: PortRow, _ rhs: PortRow) -> ComparisonResult {
    switch column {
    case .port: compare(lhs.id.port, rhs.id.port)
    case .program: compare(lhs.fullName, rhs.fullName)
    case .belongsTo: compare(lhs.belongsTo, rhs.belongsTo)
    case .reach: compare(lhs.reach, rhs.reach)
    case .connected: compare(lhs.clients, rhs.clients)
    case .idle: compare(lhs.idle.length, rhs.idle.length)
    case .pid: compare(lhs.id.pid, rhs.id.pid)
    }
  }

  private func compare<Value: Comparable>(_ lhs: Value?, _ rhs: Value?) -> ComparisonResult {
    compare(lhs, rhs, by: ComparableComparator(order: order))
  }

  /// Names the way the Finder sorts them.
  private func compare(_ lhs: String?, _ rhs: String?) -> ComparisonResult {
    compare(lhs, rhs, by: String.StandardComparator(.localizedStandard, order: order))
  }

  /// What nobody knows comes last whichever way it goes: it is not what a person looks for.
  private func compare<Comparator: SortComparator>(
    _ lhs: Comparator.Compared?, _ rhs: Comparator.Compared?, by comparator: Comparator
  ) -> ComparisonResult {
    guard let lhs, let rhs else {
      return lhs != nil ? .orderedAscending : rhs != nil ? .orderedDescending : .orderedSame
    }
    return comparator.compare(lhs, rhs)
  }
}

extension PortOrder.Column {
  /// What stands above the column, in the app and in `aam ports`.
  public var title: String {
    switch self {
    case .port: "Port"
    case .program: "Program"
    case .belongsTo: "Belongs to"
    case .reach: "Reach"
    case .connected: "Connected"
    case .idle: "Idle"
    case .pid: "PID"
    }
  }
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
