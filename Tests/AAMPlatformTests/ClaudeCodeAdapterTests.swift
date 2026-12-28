import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct ClaudeCodeAdapterTests {
  let home: TemporaryDirectory
  let adapter: ClaudeCodeAdapter
  let claude = ProcessRecord.make(
    4100, path: "/Users/dev/.local/share/claude/versions/9.9.9", arguments: ["claude"])

  init() throws {
    home = try TemporaryDirectory()
    adapter = ClaudeCodeAdapter(home: home.url, projects: DirectoryIsProject())
  }

  /// Writes a synthetic record in the shape Claude Code keeps for each of its processes.
  func record(pid: Int32, _ fields: String) throws {
    try home.file(".claude/sessions/\(pid).json", "{\"pid\": \(pid), \(fields)}")
  }

  @Test func `a recorded Claude Code process is a Session with the Harness's own facts`() throws {
    try record(
      pid: 4100,
      """
      "sessionId": "11111111-aaaa-4bbb-8ccc-000000000001", "cwd": "/work/alpha",
      "name": "Fix the login form", "status": "busy", "statusUpdatedAt": 1800000060000
      """)

    let session = try #require(adapter.sessions(in: .of(claude)).first)

    #expect(
      session.id
        == SessionID(harness: .claudeCode, value: "11111111-aaaa-4bbb-8ccc-000000000001"))
    #expect(session.root == claude.key)
    #expect(session.project == Project(root: "/work/alpha"))
    #expect(session.title == "Fix the login form")
    #expect(session.state == .working)
    #expect(session.lastActivityAt == epoch.addingTimeInterval(60))
    #expect(session.resumeCommand == "claude --resume 11111111-aaaa-4bbb-8ccc-000000000001")
    #expect(
      session.markers == ["CLAUDE_CODE_SESSION_ID": ["11111111-aaaa-4bbb-8ccc-000000000001"]])
  }

  /// Claude Code makes none like that. A person copies the command into a terminal, so nobody else may
  /// put anything into it.
  @Test(arguments: ["s; echo forged", "$(echo forged)", "--dangerously-skip-permissions", ""])
  func `an identifier that would be taken for something else gets no Resume command`(
    identifier: String
  ) throws {
    try record(
      pid: 4100,
      "\"sessionId\": \"\(identifier)\", \"cwd\": \"/work/alpha\", \"status\": \"idle\"")

    let session = try #require(adapter.sessions(in: .of(claude)).first)

    #expect(session.id.value == identifier)
    #expect(session.resumeCommand == nil)
  }

  @Test(arguments: ["1e300", "-5", "9999999999999999"])
  func `a time in the record that cannot be real is not taken for the last activity`(
    time: String
  ) throws {
    try record(
      pid: 4100,
      "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"idle\", "
        + "\"statusUpdatedAt\": \(time)")

    let session = try #require(adapter.sessions(in: .of(claude)).first)

    #expect(session.lastActivityAt == nil)
    #expect(session.state == .idle)
  }

  @Test(arguments: [
    ("busy", SessionState.working),
    ("waiting", .waiting),
    ("shell", .background),
    ("idle", .idle),
    ("a-status-from-the-future", .unknown),
  ])
  func `the Harness's status maps to a Session state`(status: String, expected: SessionState)
    throws
  {
    try record(
      pid: 4100, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"\(status)\"")

    #expect(adapter.sessions(in: .of(claude)).first?.state == expected)
  }

  @Test func `a process started as claude is recognised by its first argument`() throws {
    let renamed = ProcessRecord.make(
      4200, path: "/opt/tools/bin/some-wrapper", arguments: ["/opt/tools/bin/claude", "--resume"])
    try record(pid: 4200, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"idle\"")

    #expect(adapter.sessions(in: .of(renamed)).count == 1)
  }

  /// npm calls the file `.exe` on every system. Whoever types `claude` starts a link to it, and
  /// Claude Code starts more of itself by the file.
  @Test(arguments: ["claude", npmFile])
  func `a Claude Code from npm is found however it was started`(word: String) throws {
    let claude = ProcessRecord.make(4400, path: Self.npmFile, arguments: [word])
    try record(pid: 4400, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"idle\"")

    #expect(adapter.sessions(in: .of(claude)).map(\.id.value) == ["s"])
  }

  static let npmFile = "/opt/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe"

  /// macOS lists it until whoever has started it asks how it ended, and its record may stay as well.
  @Test func `a Claude Code that has ended is not a Session any more`() throws {
    let ended = ProcessRecord.make(
      4100, path: claude.executablePath, arguments: claude.arguments, zombie: true)
    try record(pid: 4100, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"idle\"")

    #expect(adapter.sessions(in: .of(ended)).isEmpty)
  }

  @Test func `a helper process without a record and without a terminal is not a Session`() {
    let helper = ProcessRecord.make(
      4300, path: "/Users/dev/.local/share/claude/versions/9.9.9",
      arguments: ["claude", "--some-helper-mode"], terminal: false)

    #expect(adapter.sessions(in: .of(helper)).isEmpty)
  }

  @Test func `a Claude Code process on a terminal without a record is a Session in unknown state`()
    throws
  {
    let session = try #require(adapter.sessions(in: .of(claude)).first)

    #expect(session.state == .unknown)
    #expect(session.id == SessionID(harness: .claudeCode, value: "pid-4100"))
    #expect(session.project == Project(root: "/work/alpha"))
    #expect(session.resumeCommand == nil)
    #expect(session.markers.isEmpty)
  }

  @Test func `a record that cannot be read degrades to unknown instead of failing`() throws {
    try home.file(".claude/sessions/4100.json", "{ this is not JSON")

    #expect(adapter.sessions(in: .of(claude)).first?.state == .unknown)
  }

  @Test func `a record with fields of an unexpected type keeps what it can read`() throws {
    try record(
      pid: 4100, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": 7, \"name\": [1, 2]")

    let session = try #require(adapter.sessions(in: .of(claude)).first)

    #expect(session.id.value == "s")
    #expect(session.state == .unknown)
    #expect(session.title == nil)
  }

  @Test func `a record written for another process is ignored`() throws {
    try home.file(
      ".claude/sessions/4100.json",
      "{\"pid\": 9999, \"sessionId\": \"other\", \"cwd\": \"/work/beta\", \"status\": \"idle\"}")

    #expect(adapter.sessions(in: .of(claude)).first?.id.value == "pid-4100")
  }

  @Test func `a leftover record does not turn an unrelated process into a Session`() throws {
    let node = ProcessRecord.make(4100, path: "/opt/bin/node", arguments: ["node", "server.js"])
    try record(pid: 4100, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"idle\"")

    #expect(adapter.sessions(in: .of(node)).isEmpty)
  }

  @Test func `a record that did not change is not read a second time`() throws {
    try record(pid: 4100, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"idle\"")
    #expect(adapter.sessions(in: .of(claude)).first?.state == .idle)
    let file = home.url.appendingPathComponent(".claude/sessions/4100.json").path
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file) }

    #expect(adapter.sessions(in: .of(claude)).first?.state == .idle)
  }

  @Test func `a record that changed is read again`() throws {
    try record(pid: 4100, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"idle\"")
    #expect(adapter.sessions(in: .of(claude)).first?.state == .idle)

    try record(
      pid: 4100, "\"sessionId\": \"s\", \"cwd\": \"/work/alpha\", \"status\": \"busy\", \"n\": 1")

    #expect(adapter.sessions(in: .of(claude)).first?.state == .working)
  }

  // MARK: Without a record

  /// Claude Code as it was started, a minute ago and without a terminal unless it says otherwise.
  struct Start: CustomTestStringConvertible, Sendable {
    var words: [String] = []
    var terminal = false
    var seconds = 60.0

    var testDescription: String {
      "claude \(words.joined(separator: " ")), \(terminal ? "on a terminal, " : "")\(seconds) s ago"
    }

    var process: ProcessRecord {
      .make(
        4400, path: "/opt/bin/claude", arguments: ["claude"] + words, startedAfter: -seconds,
        terminal: terminal)
    }
  }

  static let sessions = [
    Start(terminal: true),
    Start(words: ["fix the login"], terminal: true),
    Start(words: ["-p", "fix the login"]),
    Start(words: ["--print"]),
    Start(words: ["--verbose", "--output-format", "stream-json"]),
    Start(words: ["--output-format=stream-json"]),
    Start(words: ["--input-format", "stream-json"]),
    Start(words: ["--some-helper-mode"], seconds: 59),
    // A word further on is not what it was told to do.
    Start(words: ["-p", "mcp"]),
  ]
  static let helpers =
    [
      "mcp", "doctor", "update", "install", "plugin", "auth", "agents", "gateway", "import",
      "logs", "purge", "setup-token",
    ].flatMap { command in
      [
        Start(words: [command, "--print"], terminal: true), Start(words: [command], seconds: 1),
      ]
    } + [Start(words: ["--some-helper-mode"]), Start()]

  /// What a Session left behind, and what it is remembered for by a program of the system.
  let left = ProcessRecord.make(
    50, path: "/opt/bin/node", terminal: false, markers: ["CLAUDE_CODE_SESSION_ID": first])
  let hidden = ProcessRecord.make(51, path: "/bin/zsh", terminal: false)
  var remembered: Memory {
    var memory = Memory.empty
    let other = ProcessRecord.make(52, path: "/bin/zsh", terminal: false)
    for (process, harness, session) in [
      (hidden, HarnessID.claudeCode, Self.second), (left, .claudeCode, "pid-4000"),
      (other, .codex, "c1"),
    ] {
      memory.lineage[process.key] = Memory.Lineage(
        session: SessionID(harness: harness, value: session),
        project: Project(root: "/work/alpha"))
    }
    return memory
  }

  @Test(arguments: sessions)
  func `one that may be a Session leaves in doubt whose any marker is`(start: Start) {
    let reading = adapter.read(.of(start.process, left, hidden), remembering: remembered)

    #expect(reading.unknownMarkers == ["CLAUDE_CODE_SESSION_ID": [Self.first, Self.second]])
  }

  /// What is in doubt besides this Claude Code when both Sessions are known to have ended.
  func doubted(besides start: Start) -> Set<String>? {
    var memory = remembered
    for session in [Self.first, Self.second] {
      memory.sessions[SessionID(harness: .claudeCode, value: session)] = Memory.PastSession(
        project: Project(root: "/work/alpha"), title: nil,
        markers: ["CLAUDE_CODE_SESSION_ID": [session]], lastSeenAt: epoch, endedAt: epoch)
    }
    return adapter.read(.of(start.process, left, hidden), remembering: memory)
      .unknownMarkers["CLAUDE_CODE_SESSION_ID"]
  }

  @Test(arguments: [
    Start(terminal: true, seconds: 1), Start(words: ["fix the login"], terminal: true, seconds: 1),
    Start(words: ["-p", "fix the login", "--model", "opus"], seconds: 1),
    Start(words: ["--session-id", "11111111-aaaa-4bbb-8ccc-000000000003"], seconds: 1),
    Start(words: ["--some-helper-mode"], seconds: 59),
  ])
  func `one that has only just begun is none of those that have ended`(start: Start) {
    #expect(doubted(besides: start) == nil)
  }

  @Test(arguments: [
    ["--continue"], ["-c"], ["-pc"], ["--resume"], ["-r"], ["--resume", "login"],
    ["--resume=login"], ["--from-pr", "7"], ["--verbose", "--continue"],
  ])
  func `unless it goes on with an earlier one`(words: [String]) {
    #expect(
      doubted(besides: Start(words: words, terminal: true, seconds: 1))
        == [Self.first, Self.second])
  }

  @Test(arguments: [["--resume", first], ["-r", first], ["--resume=\(first)", "-p"]])
  func `one that was told which to go on with is that one`(words: [String]) {
    #expect(
      doubted(besides: Start(words: words, terminal: true, seconds: 1)) == [Self.first])
  }

  @Test(arguments: [[], ["--resume", first], ["-p", "fix the login"]])
  func `one that does not tell for a minute may be any by then`(words: [String]) {
    #expect(
      doubted(besides: Start(words: words, terminal: true, seconds: 60))
        == [Self.first, Self.second])
  }

  @Test(arguments: helpers)
  func `one that only helps does not`(start: Start) {
    #expect(
      adapter.read(.of(start.process, left, hidden), remembering: remembered).unknownMarkers
        == [:])
  }

  @Test func `nor does one that has told which Session it is`() throws {
    let process = Start(terminal: true).process
    func unknown() -> [String: Set<String>] {
      adapter.read(.of(process, left), remembering: .empty).unknownMarkers
    }
    let doubt = ["CLAUDE_CODE_SESSION_ID": Set([Self.first])]
    #expect(unknown() == doubt)
    try home.file(".claude/sessions/4400.json", "{ this is not JSON")
    #expect(unknown() == doubt)
    try record(pid: 4400, "\"status\": \"idle\"")
    #expect(unknown() == doubt)

    try record(pid: 4400, "\"sessionId\": \"s\", \"status\": \"idle\"")
    #expect(unknown() == [:])
  }

  @Test func `without anything marked there is nothing to doubt`() {
    #expect(adapter.read(.of(claude), remembering: .empty).unknownMarkers == [:])
  }

  @Test func `what may be such a Session's is not left behind`() {
    func loose(besides process: ProcessRecord, at now: Double = 0) -> [AttributedProcess] {
      struct Unused: ProcessSource {
        func snapshot() -> Snapshot { Snapshot(takenAt: epoch, processes: []) }
      }
      let memory = remembered
      return Observer(source: Unused(), adapters: [adapter], projects: DirectoryIsProject())
        .observe(
          Snapshot(takenAt: epoch.addingTimeInterval(now), processes: [process, left, hidden]),
          remembering: memory, index: AttributionIndex(memory: memory)
        ).inventory.projects.flatMap(\.loose)
    }

    let doubted = loose(besides: Start(words: ["--some-helper-mode"], seconds: 0).process)
    #expect(doubted.map(\.process.pid) == [50, 51])
    #expect(doubted.allSatisfy { $0.isOwnerUnknown && !$0.isOrphan })

    let settled = loose(besides: Start(words: ["--some-helper-mode"], seconds: 0).process, at: 60)
    #expect(settled.map(\.process.pid) == [50, 51])
    #expect(settled.allSatisfy { $0.isOrphan && !$0.isOwnerUnknown })
  }

  // MARK: What it was started with

  static let first = "11111111-aaaa-4bbb-8ccc-000000000001"
  static let second = "11111111-aaaa-4bbb-8ccc-000000000002"

  @Test(arguments: [
    (["-p", "--session-id", first], first),
    (["--resume", first, "--verbose"], first),
    (["-r", first], first),
    (["--session-id=\(first)"], first),
    (["--resume=\(first)"], first),
    // It goes on in a copy, and what it starts is marked with that.
    (["--resume", first, "--fork-session", "--session-id", second], second),
    // A person is asked which one, or looks for it by a word.
    (["--resume"], nil),
    (["--resume", "--verbose"], nil),
    (["--resume", "login"], nil),
    ([], nil),
  ])
  func `the session it was told to begin or to go on with`(words: [String], session: String?) {
    let claude = ProcessRecord.make(1, path: "/opt/bin/claude", arguments: ["claude"] + words)
    let other = ProcessRecord.make(2, path: "/opt/bin/node", arguments: ["node"] + words)

    #expect(claude.claudeSession == session)
    #expect(other.claudeSession == nil)
  }
}
