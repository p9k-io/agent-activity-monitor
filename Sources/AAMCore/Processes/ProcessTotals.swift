/// What a line of the table adds up: a process alone, or with everything it has started.
struct ProcessTotals {
  /// Of what macOS tells. It is nothing where macOS tells nothing.
  private(set) var usage: ProcessUsage
  private(set) var memoryBytes: UInt64
  private(set) var idle: IdleTime
  /// Whether macOS tells what any of them takes.
  private(set) var isMeasured: Bool
  /// Whether it tells for any of them what they read and write.
  private(set) var tellsDisk: Bool

  init(_ profile: ProcessProfile) {
    usage = profile.usage
    memoryBytes = profile.process.memoryBytes
    idle = profile.idle
    isMeasured = profile.process.isMeasured
    tellsDisk = profile.process.disk != nil
  }

  mutating func add(_ other: ProcessTotals) {
    usage.add(other.usage)
    memoryBytes += other.memoryBytes
    idle = idle.shorter(other.idle)
    isMeasured = isMeasured || other.isMeasured
    tellsDisk = tellsDisk || other.tellsDisk
  }
}

extension IdleTime {
  /// The shorter one of two. Whoever nobody watches says nothing about the other.
  func shorter(_ other: IdleTime) -> IdleTime {
    switch (self, other) {
    // Together they have worked for as long as whichever began first.
    case (.busy(let since), .busy(let otherSince)):
      .busy(since: [since, otherSince].compactMap(\.self).min())
    case (.notWatched, _), (.idle, .busy): other
    case (_, .notWatched), (.busy, _): self
    case (.idle(let since, let exactly), .idle(let otherSince, let otherExactly)):
      // One of two that began at the same moment has surely lasted no longer than that.
      since == otherSince
        ? .idle(since: since, exactly: exactly || otherExactly) : since > otherSince ? self : other
    }
  }
}
