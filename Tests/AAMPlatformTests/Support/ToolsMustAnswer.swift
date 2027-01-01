import Foundation

/// Whether a tool of macOS that runs out of time fails the test that asked it.
///
/// Tests run beside each other and keep the Mac busy, so a tool may not answer in time, which says
/// nothing about its output. CI runs one test at a time, and there it has to answer.
let toolsMustAnswer = ProcessInfo.processInfo.environment["AAM_TOOLS_MUST_ANSWER"] == "1"
