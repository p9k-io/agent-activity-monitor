import AAMPlatform
import Foundation

/// Shuts a simulator down the way Xcode's own tool does, instead of ending its processes.
public struct SimulatorControl: Sendable {
  /// Runs `xcrun` with these arguments and says whether it did what they ask for.
  public typealias Runner = @Sendable ([String]) -> Bool

  private let onlyEnd: OnlyEnd
  private let run: Runner

  public init(onlyEnd: OnlyEnd = OnlyEnd(), run: @escaping Runner = SimulatorControl.xcrun()) {
    self.onlyEnd = onlyEnd
    self.run = run
  }

  /// Whether the simulator was shut down. Anything but a device identifier is refused, and so is
  /// everything while only one program may be touched: a simulator runs many.
  public func shutDown(device: String) -> Bool {
    guard onlyEnd.path == nil, UUID(uuidString: device) != nil else { return false }
    return run(["simctl", "shutdown", device])
  }

  /// Nobody can close the dialog or quit the app before there is an answer, so it has to come within
  /// a minute. If the simulator goes later than that, its processes tell.
  public static func xcrun() -> Runner {
    xcrun(at: URL(fileURLWithPath: "/usr/bin/xcrun"), limit: .seconds(60))
  }

  static func xcrun(at tool: URL, limit: Duration) -> Runner {
    // The environment may say which Xcode to use.
    let runner = ToolRunner(tool, limit: limit, environment: nil)
    return { runner.output(adding: $0) != nil }
  }
}
