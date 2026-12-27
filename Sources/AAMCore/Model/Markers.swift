/// Markers: environment variables, and for each the values that say whose a process is.
extension [String: Set<String>] {
  /// These markers and the others together.
  public func union(_ others: Self) -> Self {
    merging(others) { $0.union($1) }
  }

  /// Without the values the others have. A variable none of whose values is left goes as well.
  public func subtracting(_ others: Self) -> Self {
    reduce(into: [:]) { rest, marker in
      let values = marker.value.subtracting(others[marker.key] ?? [])
      if !values.isEmpty { rest[marker.key] = values }
    }
  }
}
