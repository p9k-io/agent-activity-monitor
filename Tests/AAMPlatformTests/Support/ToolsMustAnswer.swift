import Foundation
import Testing

/// Whether a tool of macOS that runs out of time fails the test that asked it.
///
/// Tests run beside each other and keep the Mac busy, so a tool may not answer in time and says
/// nothing about its output then. CI asks these tests in a step of their own, with nothing else
/// running, and leaves them out before.
let toolsMustAnswer = ProcessInfo.processInfo.environment["AAM_TOOLS_MUST_ANSWER"] == "1"

extension Trait where Self == ConditionTrait {
  /// For a test that asks a tool of macOS.
  static var asksTool: Self {
    .enabled(
      if: toolsMustAnswer || ProcessInfo.processInfo.environment["CI"] == nil,
      "CI has a step of its own for it")
  }
}
