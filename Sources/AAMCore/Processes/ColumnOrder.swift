import Foundation

// How the tables of processes and of ports compare what stands in a column.

extension SortOrder {
  /// What nobody knows, or what is not there, comes last whichever way it goes: it is not what a
  /// person looks for.
  func compare<Value: Comparable>(_ lhs: Value?, _ rhs: Value?) -> ComparisonResult {
    compare(lhs, rhs) { $0 < $1 ? .orderedAscending : $1 < $0 ? .orderedDescending : .orderedSame }
  }

  /// Names the way the Finder sorts them.
  func compare(names lhs: String?, _ rhs: String?) -> ComparisonResult {
    compare(lhs, rhs) { $0.localizedStandardCompare($1) }
  }

  private func compare<Value>(
    _ lhs: Value?, _ rhs: Value?, by comparator: (Value, Value) -> ComparisonResult
  ) -> ComparisonResult {
    guard let lhs, let rhs else {
      return lhs != nil ? .orderedAscending : rhs != nil ? .orderedDescending : .orderedSame
    }
    return self == .forward ? comparator(lhs, rhs) : comparator(rhs, lhs)
  }
}

extension IdleTime {
  /// Larger for whoever has done nothing for longer. The moment it began does not change, so two
  /// idle processes never trade places as they would when their minutes were compared.
  var length: Double? {
    switch self {
    case .notWatched: nil
    case .busy: -.infinity
    case .idle(let since, _): -since.timeIntervalSinceReferenceDate
    }
  }
}
