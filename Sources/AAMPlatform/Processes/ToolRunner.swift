import Foundation
import Synchronization

/// Runs another program and gives back what it printed.
///
/// One that takes too long is left to itself, because only Cleanup may send a signal to a
/// process. Nobody reads what it prints any more, and no other one starts before it has ended.
public final class ToolRunner: Sendable {
  private let tool: URL
  private let arguments: [String]
  private let limit: Duration
  private let environment: [String: String]?
  private let isRunning = Mutex(false)

  /// - Parameters:
  ///   - arguments: What it is given every time.
  ///   - environment: All it sees of one, or nil for that of whoever runs this. Number formats must
  ///     not depend on the language of a person.
  public init(
    _ tool: URL, arguments: [String] = [], limit: Duration = .seconds(5),
    environment: [String: String]? = ["LC_ALL": "C"]
  ) {
    self.tool = tool
    self.arguments = arguments
    self.limit = limit
    self.environment = environment
  }

  /// What it printed. Nil when it failed or did not finish in time, and as long as an earlier
  /// one still runs.
  ///
  /// - Parameter more: What it is given this time, behind what it is always given.
  public func output(adding more: [String] = []) -> String? {
    let mayStart = isRunning.withLock { isRunning in
      defer { isRunning = true }
      return !isRunning
    }
    guard mayStart else { return nil }

    let process = Process()
    let output = Pipe()
    let hasEnded = DispatchSemaphore(value: 0)
    process.executableURL = tool
    process.arguments = arguments + more
    // Set to nil it would be empty, and not that of this process.
    if let environment { process.environment = environment }
    // It may listen to keys, and must not take what is meant for whoever runs it.
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.terminationHandler = { [self] _ in
      isRunning.withLock { $0 = false }
      hasEnded.signal()
    }
    let deadline = DispatchTime.now() + limit / .seconds(1)
    do {
      try process.run()
    } catch {
      isRunning.withLock { $0 = false }
      return nil
    }
    // When it prints on after that, the system ends it.
    defer { try? output.fileHandleForReading.close() }
    guard let printed = Self.read(output.fileHandleForReading.fileDescriptor, until: deadline),
      hasEnded.wait(timeout: deadline) == .success, process.terminationStatus == 0
    else { return nil }
    return String(decoding: printed, as: UTF8.self)
  }

  /// Everything up to the end of a pipe. Nil when the end does not come in time.
  private static func read(_ pipe: Int32, until deadline: DispatchTime) -> [UInt8]? {
    var read: [UInt8] = []
    var buffer = [UInt8](repeating: 0, count: 1 << 16)
    while case let now = DispatchTime.now(), now < deadline {
      let left = (deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000
      var request = pollfd(fd: pipe, events: Int16(POLLIN), revents: 0)
      // Nothing to read yet, or interrupted: the time that is left decides.
      guard poll(&request, 1, Int32(clamping: left + 1)) > 0 else { continue }
      let count = Darwin.read(pipe, &buffer, buffer.count)
      guard count != 0 else { return read }
      read += buffer.prefix(max(0, count))
    }
    return nil
  }
}
