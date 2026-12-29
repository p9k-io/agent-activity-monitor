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
      byColumn(lhs, rhs), SortOrder.forward.compare(lhs.id.port, rhs.id.port),
      SortOrder.forward.compare(lhs.id.pid, rhs.id.pid),
    ]
    return results.first { $0 != .orderedSame } ?? .orderedSame
  }

  private func byColumn(_ lhs: PortRow, _ rhs: PortRow) -> ComparisonResult {
    switch column {
    case .port: order.compare(lhs.id.port, rhs.id.port)
    case .program: order.compare(names: lhs.fullName, rhs.fullName)
    case .belongsTo: order.compare(names: lhs.belongsTo, rhs.belongsTo)
    case .reach: order.compare(lhs.reach, rhs.reach)
    case .connected: order.compare(lhs.clients, rhs.clients)
    case .idle: order.compare(lhs.idle.length, rhs.idle.length)
    case .pid: order.compare(lhs.id.pid, rhs.id.pid)
    }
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
