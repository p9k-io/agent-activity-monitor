import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What the app and the command line tool look at this Mac with.
struct SystemObserverTests {
  /// Seconds between two looks. The kernel may answer with ticks that are up to a second old, and
  /// from the same ticks nobody can tell what the Mac did.
  static let pause: TimeInterval = 1.1

  /// An empty home, so that nothing is read of whoever runs the tests.
  let home: TemporaryDirectory

  init() throws {
    home = try TemporaryDirectory()
  }

  /// This Mac, on which launchd says that it runs one thing. The real one answers only one test at
  /// a time.
  func parts() -> SystemParts {
    SystemParts(
      home: home.url,
      launchdList: ToolRunner(
        URL(fileURLWithPath: "/usr/bin/printf"),
        arguments: [#"PID\tStatus\tLabel\n501\t0\tcom.example.sync\n"#]))
  }

  func expectEverything(of sample: Sample) {
    #expect(sample.machine != nil)
    #expect(sample.facts.sockets?.unreadable.contains(getpid()) == false)
    #expect(sample.facts.keepAwake != nil)
    #expect(sample.facts.mayRunMachines?.contains(getpid()) == false)
    #expect(sample.facts.launch?.person.labelByPID == [501: "com.example.sync"])
    #expect(sample.facts.launch?.system?.labelByPID.isEmpty == false)
    #expect(sample.profiles.count == sample.observation.snapshot.processes.count)
  }

  @Test func `the command line tool finds out everything about this Mac at once`() {
    let sample = Monitor(parts(), store: nil).sample(
      over: Self.pause, detail: [.sockets, .profiles])

    expectEverything(of: sample)
  }

  @Test func `the app finds out the same, some of it a look later`() async throws {
    let sampler = Sampler(parts(), store: nil)
    _ = await sampler.tick([.sockets, .signatures])
    await sampler.settle()
    try await Task.sleep(for: .seconds(Self.pause))

    let sample = await sampler.tick([.sockets, .signatures, .profiles])

    expectEverything(of: sample)
    #expect(sample.profiles.contains { $0.signature?.signer == .apple })
  }

  @Test func `only whoever looks again asks a Host what it calls its places`() {
    #expect(parts().hosts.isEmpty)
    #expect(SystemParts(home: home.url, isLookingAgain: true).hosts.count == 1)
  }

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
