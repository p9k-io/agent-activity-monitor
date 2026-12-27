import Foundation
import Synchronization

/// Runs a tool of macOS and gives back what it printed.
///
/// One that takes too long is left to itself, because only Cleanup may send a signal to a
/// process. Nobody reads what it prints any more, and no other one starts before it has ended.
public final class ToolRunner: Sendable {
  private let tool: URL
  private let arguments: [String]
  private let limit: Duration
  private let isRunning = Mutex(false)

  public init(_ tool: URL, arguments: [String], limit: Duration = .seconds(5)) {
    self.tool = tool
    self.arguments = arguments
    self.limit = limit
  }

  /// What it printed. Nil when it failed or did not finish in time, and as long as an earlier
  /// one still runs.
  func output() -> String? {
    let mayStart = isRunning.withLock { isRunning in
      defer { isRunning = true }
      return !isRunning
    }
    guard mayStart else { return nil }

    let process = Process()
    let output = Pipe()
    let hasEnded = DispatchSemaphore(value: 0)
    process.executableURL = tool
    process.arguments = arguments
    // Number formats must not depend on the user's locale.
    process.environment = ["LC_ALL": "C"]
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
