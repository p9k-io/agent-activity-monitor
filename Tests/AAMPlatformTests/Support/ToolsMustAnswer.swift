import Foundation

/// Whether a tool of macOS that runs out of time fails the test that asked it.
///
/// Tests run beside each other and keep the Mac busy, so a tool may not answer in time and says
/// nothing about its output then. CI asks these tests once more with nothing else running.
let toolsMustAnswer = ProcessInfo.processInfo.environment["AAM_TOOLS_MUST_ANSWER"] == "1"
