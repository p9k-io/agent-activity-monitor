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
    let results = [
      byColumn(lhs, rhs), SortOrder.forward.compare(lhs.process.pid, rhs.process.pid),
    ]
    return results.first { $0 != .orderedSame } ?? .orderedSame
  }

  private func byColumn(_ lhs: ProcessRow, _ rhs: ProcessRow) -> ComparisonResult {
    switch column {
    case .name: byName(lhs, rhs)
    case .verdict: order.compare(lhs.verdict.kind.rank, rhs.verdict.kind.rank)
    case .cpu: order.compare(lhs.cpuPercent, rhs.cpuPercent)
    case .memory: order.compare(lhs.memoryBytes, rhs.memoryBytes)
    case .disk: order.compare(lhs.diskPerSecond, rhs.diskPerSecond)
    case .idle: order.compare(lhs.idle.length, rhs.idle.length)
    case .ports: order.compare(lhs.ports.first, rhs.ports.first)
    case .belongsTo: order.compare(names: lhs.belongsTo, rhs.belongsTo)
    case .pid: order.compare(lhs.process.pid, rhs.process.pid)
    }
  }

  private func byName(_ lhs: ProcessRow, _ rhs: ProcessRow) -> ComparisonResult {
    let byName = order.compare(names: lhs.name, rhs.name)
    return byName == .orderedSame
      ? order.compare(names: lhs.ownDetail ?? "", rhs.ownDetail ?? "") : byName
  }
}

extension Verdict.Kind {
  /// From what can go to what has to stay.
  fileprivate var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
