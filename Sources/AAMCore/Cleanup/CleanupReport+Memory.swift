// The memory in use on this Mac before and after a Cleanup. macOS needs a moment until the second
// figure is true, so for about two seconds there is only the first one.

extension CleanupReport {
  /// The memory in use as parts of all there is.
  public struct MemoryBar: Sendable, Equatable {
    /// How much it was when the person said yes, from 0 to 1.
    public let before: Double
    /// How much it is now. The same as before until somebody has measured it, so that a bar can move
    /// from there.
    public let now: Double
  }

  /// The line below the bar. Its beginning stays the same when the second figure comes. Nil when
  /// there is nothing to compare with.
  public var memoryLine: String? {
    memoryText
      ?? usedBefore.map { "Memory in use on this Mac: \(Format.memory($0)) before" }
  }

  /// - Parameter physical: The memory this Mac has.
  public func memoryBar(of physical: UInt64) -> MemoryBar? {
    guard physical > 0, let usedBefore else { return nil }
    func part(_ bytes: UInt64) -> Double { min(1, Double(bytes) / Double(physical)) }
    return MemoryBar(before: part(usedBefore), now: part(usedAfter ?? usedBefore))
  }
}
