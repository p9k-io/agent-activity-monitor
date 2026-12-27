import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What the app and the command line tool look at this Mac with.
struct SystemObserverTests {
  @Test func `a window of OpenCode is a Session, and what runs for it is known by its marker`()
    throws
  {
    let home = try OpenCodeHome()
    try home.add("ses_a", title: "Fix the login", busy: 100, idle: 200)
    let program = try home.scratch.directory("bin").appendingPathComponent("opencode")
    try FileManager.default.copyItem(at: Helper.url, to: program)
    let window = Process()
    window.executableURL = program
    window.arguments = ["sleep", "30"]
    try window.run()
    let tool = try Helper.sleeping(environment: ["OPENCODE_SESSION_ID": "ses_a"])
    defer {
      window.terminate()
      tool.terminate()
    }
    let parts = SystemParts(home: home.url)

    let snapshot = parts.source.snapshot(refreshingOtherUsers: false)

    func process(_ started: Process) -> ProcessRecord? {
      snapshot.processes.first { $0.pid == started.processIdentifier }
    }
    #expect(process(tool)?.markers == ["OPENCODE_SESSION_ID": "ses_a"])
    // It showed the conversation the last time somebody looked.
    let root = try #require(process(window)?.key)
    let id = SessionID(harness: .openCode, value: "ses_a")
    var memory = Memory.empty
    memory.lineage[root] = Memory.Lineage(session: id, project: Project(root: "/work/alpha"))
    let reading = parts.observer.observe(
      snapshot, remembering: memory, index: AttributionIndex(memory: memory))
    let session = reading.sessions.first { $0.root == root }
    #expect(session?.id == id)
    #expect(session?.title == "Fix the login")
  }
}
