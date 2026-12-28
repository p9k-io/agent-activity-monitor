/// Signs that a process is at work which are too small to show in its Idle time.
public struct StillnessSigns: Sendable, Equatable {
  /// How often each process has called the system since it started. One that is missing could not
  /// be read, or has called it more often than the system counts.
  public var calls: [Int32: Int]
  /// Who keeps the Mac awake.
  public var keepAwake: Set<Int32>

  public init(calls: [Int32: Int] = [:], keepAwake: Set<Int32> = []) {
    self.calls = calls
    self.keepAwake = keepAwake
  }
}
