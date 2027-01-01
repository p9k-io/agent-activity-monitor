import AAMCore
import AAMPlatform
import Darwin

/// Sends signals, each only to the process that was meant.
struct Signals: Sendable {
  private static let pollInterval: Duration = .milliseconds(100)

  private let kill: @Sendable (_ pid: Int32, _ signal: Int32) -> Int32

  /// - Parameter kill: Sends a signal. Tests look at what would leave.
  init(kill: @escaping @Sendable (_ pid: Int32, _ signal: Int32) -> Int32 = { Darwin.kill($0, $1) })
  {
    self.kill = kill
  }

  /// Whether the signal has left.
  @discardableResult
  func send(_ signal: Int32, to key: ProcessRecord.Key) -> Bool {
    // To the system 0 and what is below it are whole groups of processes, and -1 is all of them.
    // Who it is was asked before. It is asked again here, because the identifier can be somebody
    // else's by now.
    guard key.pid > 1, Self.isRunning(key) else { return false }
    return kill(key.pid, signal) == 0
  }

  /// Whether this very process still runs. A zombie has exited already; it only waits for its
  /// parent.
  static func isRunning(_ key: ProcessRecord.Key) -> Bool {
    guard let process = KernelProcessTable.process(key.pid) else { return false }
    return process.startedAt == key.startedAt && !process.isZombie
  }

  /// Waits until the processes have exited or the time is up. Returns those still running.
  static func waitForExit(
    of keys: [ProcessRecord.Key], upTo limit: Duration
  ) async -> [ProcessRecord.Key] {
    let deadline = ContinuousClock.now + limit
    var running = keys.filter(isRunning)
    while !running.isEmpty, ContinuousClock.now < deadline {
      try? await Task.sleep(for: pollInterval)
      running = running.filter(isRunning)
    }
    return running
  }
}
