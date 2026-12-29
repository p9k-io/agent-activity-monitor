import Foundation
import Testing

@testable import AAMPlatform

/// How another program is asked. What happens when it gives no answer is in `NettopRunnerTests`.
struct ToolRunnerTests {
  private let scratch: TemporaryDirectory

  init() throws { scratch = try TemporaryDirectory() }

  private func tool(_ script: String) throws -> URL {
    let tool = try scratch.file("tool", "#!/bin/sh\n\(script)\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    return tool
  }

  @Test func `what one question adds comes after what the tool is always given`() throws {
    let runner = ToolRunner(try tool(#"printf '%s|' "$@""#), arguments: ["list"])

    #expect(runner.output(adding: ["one", "two words"]) == "list|one|two words|")
    #expect(runner.output() == "list|")
  }

  @Test func `a tool sees nothing of the environment unless it has to`() throws {
    let tool = try tool(#"echo "${HOME-nothing}, ${LC_ALL-nothing}""#)
    let own = ProcessInfo.processInfo.environment

    #expect(ToolRunner(tool).output() == "nothing, C\n")
    #expect(
      ToolRunner(tool, environment: nil).output()
        == "\(own["HOME"] ?? "nothing"), \(own["LC_ALL"] ?? "nothing")\n")
  }
}
