import Foundation

/// How a list of programs is sorted, for a table whose columns a person clicks.
///
/// The rests come last whichever way it goes, because nobody can do anything about them.
public struct ProgramOrder: SortComparator, Sendable {
  public let column: ProgramReport.Order
  /// The most comes first unless the person turns the list around.
  public var order = SortOrder.reverse

  public init(by column: ProgramReport.Order) {
    self.column = column
  }

  public func compare(_ lhs: ProgramTotal, _ rhs: ProgramTotal) -> ComparisonResult {
    let (first, second) = order == .reverse ? (rhs, lhs) : (lhs, rhs)
    // Programs that took the same have a fixed order, by name.
    let before = (lhs.restNumber, first.amount(for: column), lhs.program)
    let after = (rhs.restNumber, second.amount(for: column), rhs.program)
    if before < after { return .orderedAscending }
    return after < before ? .orderedDescending : .orderedSame
  }
}
