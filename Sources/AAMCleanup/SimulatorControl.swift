import Foundation

/// Shuts a simulator down the way Xcode's own tool does, instead of ending its processes.
public struct SimulatorControl: Sendable {
  private let onlyEnd: OnlyEnd
  private let run: @Sendable ([String]) -> Int32

  /// - Parameter run: Runs `xcrun` with the given arguments and returns its exit status.
  public init(
    onlyEnd: OnlyEnd = OnlyEnd(),
    run: @escaping @Sendable ([String]) -> Int32 = SimulatorControl.xcrun
  ) {
    self.onlyEnd = onlyEnd
    self.run = run
  }

  /// Whether the simulator was shut down. Anything but a device identifier is refused, and so is
  /// everything while only one program may be touched: a simulator runs many.
  public func shutDown(device: String) -> Bool {
    guard onlyEnd.path == nil, UUID(uuidString: device) != nil else { return false }
    return run(["simctl", "shutdown", device]) == 0
  }

  public static func xcrun(_ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      return -1
    }
    process.waitUntilExit()
    return process.terminationStatus
  }
}
