import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// OpenCode starts its servers by the path of its own file, so nothing but that path tells what they
/// are. Whatever a package calls the file, the same has to be found. Everything here is made up.
struct OpenCodeInstallationTests {
  typealias Scene = OpenCodeScene

  enum Installation: String, CaseIterable, CustomTestStringConvertible {
    case homebrew = "/opt/homebrew/Cellar/opencode-v2/2.7.0/bin/opencode"
    /// Nix has put a starter in its place.
    case nix = "/nix/store/abc-opencode-2.7.0/bin/.opencode-wrapped"
    case node = "/opt/lib/node_modules/@opencode/cli-node/bin/opencode2-node.exe"
    case source = "/opt/bin/bun"

    var testDescription: String { rawValue }

    /// A window has what a person typed for its first word.
    func window(_ pid: Int32, _ words: String...) -> ProcessRecord {
      if self == .source {
        return .make(
          pid, path: rawValue,
          arguments: ["bun", "run", "--cwd", "packages/cli", "src/index.ts"] + words,
          cwd: "/work/opencode")
      }
      return .make(pid, path: rawValue, arguments: ["opencode"] + words, cwd: "/work/alpha")
    }

    func service(_ pid: Int32, below window: Int32) -> ProcessRecord {
      let script = self == .source ? ["/work/opencode/packages/cli/src/index.ts"] : []
      return .make(
        pid, parent: window, path: rawValue,
        arguments: [rawValue] + script + ["serve", "--service"],
        cwd: "/home/someone", terminal: false)
    }
  }

  @Test(arguments: ["/work/opencode", "/work/opencode/packages/cli"])
  func `the source window can connect to an installed service`(directory: String) {
    let window = ProcessRecord.make(
      10, path: Installation.source.rawValue,
      arguments: [
        "bun", "run", "--cwd", "packages/cli", "src/index.ts", "-s", "ses_a",
        "--server", "localhost:4096",
      ], cwd: directory)
    let session = scene.read([window, Scene.service(20)]).session("ses_a")
    #expect(session?.root.pid == 10)
    #expect(session?.engines.map(\.pid) == [20])
  }

  @Test(arguments: [
    ["run", "--cwd", "packages/cli", "src/index.ts"],
    ["/work/other/packages/cli/src/index.ts"], ["src/index.ts"],
    ["other.ts", "/work/opencode/packages/cli/src/index.ts"],
    ["--eval", "/work/opencode/packages/cli/src/index.ts"],
  ])
  func `other Bun scripts are neither windows nor servers`(words: [String]) {
    let process = ProcessRecord.make(
      10, path: "/opt/bin/bun", arguments: ["bun"] + words + ["serve", "--service"],
      cwd: "/work/other")
    #expect(!OpenCodeProcesses(.of(process)).isRunning)
  }

  @Test func `the source window has a server of its own over standard input`() {
    let window = Installation.source.window(10, "-s", "ses_a", "--standalone")
    let server = ProcessRecord.make(
      20, parent: 10, path: "/opt/bin/bun",
      arguments: ["bun", "/work/opencode/packages/cli/src/index.ts", "serve", "--stdio"])
    let processes = OpenCodeProcesses(.of(window, server))
    #expect(processes.windows.map(\.server?.pid) == [20])
  }

  static let claude = "00000000-0000-4000-8000-000000000001"

  let scene: OpenCodeScene

  init() throws {
    scene = try OpenCodeScene()
    try scene.home.add("ses_a", busy: 200, idle: 300)
    try scene.home.add("ses_b", in: "/work/beta", busy: 990, claimed: 990)
    try scene.home.setClaudeSession(Self.claude, of: "ses_b")
    // Claude Code notes each of its sessions here, also one that a server has asked for.
    try scene.home.scratch.file(
      ".claude/sessions/30.json",
      #"{"pid":30,"sessionId":"\#(Self.claude)","cwd":"/work/beta","status":"busy"}"#)
  }

  /// The window of an idle conversation, the service it was the first to need, and Claude Code that
  /// works in there for another conversation.
  private func look(_ installation: Installation, remembering memory: inout Memory) -> Reading {
    scene.look(
      [
        installation.window(10, "--session", "ses_a"), installation.service(20, below: 10),
        Scene.claude(30, "--resume", Self.claude, below: 20, at: 600),
      ], remembering: &memory)
  }

  @Test(arguments: Installation.allCases)
  func `the service a window has started works for everybody`(installation: Installation) {
    var memory = Memory.empty

    let reading = look(installation, remembering: &memory)

    #expect(reading.engines.map(\.engine.root.pid) == [20])
    #expect(reading.engines.map(\.engine.comesBack) == [true])
    #expect(reading.inventory.session(owning: 20) == nil)
    // Claude Code in there is no Session of its own, and belongs to its conversation.
    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    #expect(reading.sessions.map(\.state) == [.idle, .working])
    #expect(reading.inventory.session(owning: 30)?.id.value == "ses_b")
  }

  @Test(arguments: Installation.allCases)
  func `whoever ends that window ends nothing else`(installation: Installation) throws {
    var memory = Memory.empty
    let reading = look(installation, remembering: &memory)

    let proposal = try #require(Self.proposer(reading, memory).proposal(for: Self.window))

    #expect(proposal.targets.map(\.process.pid) == [10])
  }

  /// Its database holds a run that is not over. A server that can lead it has to be there.
  @Test(arguments: Installation.allCases)
  func `a window at work is at work`(installation: Installation) throws {
    try scene.home.add("ses_c", busy: 900, written: 990, claimed: 900)

    let reading = scene.read([
      installation.window(10, "--session", "ses_c"), installation.service(20, below: 10),
    ])

    #expect(reading.session("ses_c")?.state == .working)
    #expect(reading.session("ses_c")?.engines.map(\.pid) == [20])
  }

  private static let window = CleanupSubject.session(
    SessionID(harness: .openCode, value: "ses_a"))

  private static func proposer(_ reading: Reading, _ memory: Memory) -> CleanupProposer {
    CleanupProposer(
      reading: reading, planner: CleanupPlanner(ownUser: 501, protected: []), memory: memory,
      findings: [], groups: [], requests: [],
      facts: MachineFacts(sockets: SocketTable(), keepAwake: [], mayRunMachines: []))
  }
}
