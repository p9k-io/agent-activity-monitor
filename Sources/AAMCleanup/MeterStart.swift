import AAMPlatform
import Foundation

enum MeterStart {
  private static let runner = ToolRunner(
    URL(fileURLWithPath: "/bin/launchctl"), arguments: ["kickstart"])

  static func request(_ label: String, user: UInt32) -> Bool {
    guard let target = target(label, user: user), user == getuid(), !MeterJob.restricted else {
      return false
    }
    return runner.output(adding: [target]) != nil
  }

  static func target(_ label: String, user: UInt32) -> String? {
    guard user > 0, MeterListing.supports(label) else { return nil }
    return "gui/\(user)/\(label)"
  }
}
