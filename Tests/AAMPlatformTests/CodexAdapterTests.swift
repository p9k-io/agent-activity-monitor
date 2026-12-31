import AAMCore
import AAMPlatform
import Foundation
import Synchronization
import Testing

struct CodexAdapterTests {
  let home: TemporaryDirectory
  let codex = ProcessRecord.make(5100, path: "/opt/tools/bin/codex", arguments: ["codex"])
  let thread = "22222222-aaaa-7bbb-8ccc-000000000001"

  init() throws {
    home = try TemporaryDirectory()
  }

  func adapter(open: [Int32: [String]] = [:]) -> CodexAdapter {
    CodexAdapter(
      home: home.url, projects: DirectoryIsProject(), openFiles: DeclaredOpenFiles(byPID: open))
  }

  /// Writes a synthetic rollout file and returns its path.
  func rollout(
    _ id: String,
    startedAt stamp: String = "2026-01-05T08-00-00",
    events: [String]
  ) throws -> String {
    let meta =
      "{\"timestamp\":\"2026-01-05T08:00:00.000Z\",\"type\":\"session_meta\",\"payload\":{}}"
    return try home.file(
      ".codex/sessions/2026/01/05/rollout-\(stamp)-\(id).jsonl",
      ([meta] + events).joined(separator: "\n") + "\n"
    ).path
  }

  func event(_ type: String, at time: String) -> String {
    "{\"timestamp\":\"2026-01-05T\(time).000Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"\(type)\"}}"
  }

  @Test func `a Codex process with an open rollout is a Session of that thread`() throws {
    let path = try rollout(thread, events: [event("task_started", at: "08:01:00")])
    try home.file(
      ".codex/session_index.jsonl",
      "{\"id\":\"\(thread)\",\"thread_name\":\"Tidy the importer\",\"updated_at\":\"x\"}\n")

    let session = try #require(adapter(open: [5100: [path]]).sessions(in: .of(codex)).first)

    #expect(session.id == SessionID(harness: .codex, value: thread))
    #expect(session.root == codex.key)
    #expect(session.project == Project(root: "/work/alpha"))
    #expect(session.title == "Tidy the importer")
    #expect(session.state == .working)
    #expect(session.resumeCommand == "codex resume \(thread)")
  }

  @Test(arguments: [
    (["task_started", "task_complete"], SessionState.idle),
    (["task_started", "turn_aborted"], .idle),
    (["task_started", "task_complete", "task_started"], .working),
    (["token_count"], .unknown),
  ])
  func `the last turn event decides the state`(events: [String], expected: SessionState) throws {
    let lines = events.enumerated().map { event($1, at: "08:0\($0 + 1):00") }
    let path = try rollout(thread, events: lines)

    #expect(adapter(open: [5100: [path]]).sessions(in: .of(codex)).first?.state == expected)
  }

  @Test func `the last line's time is the last activity`() throws {
    let path = try rollout(
      thread,
      events: [event("task_started", at: "08:01:00"), event("task_complete", at: "08:05:30")])
    let expected = try Date("2026-01-05T08:05:30Z", strategy: .iso8601)

    let session = try #require(adapter(open: [5100: [path]]).sessions(in: .of(codex)).first)

    #expect(session.lastActivityAt == expected)
  }

  /// A line of the kind a long turn writes by the thousand: tool output, far larger than a turn
  /// event and not one.
  func toolOutput(_ text: String, at time: String = "08:02:00") -> String {
    "{\"timestamp\":\"2026-01-05T\(time).000Z\",\"type\":\"response_item\","
      + "\"payload\":{\"type\":\"custom_tool_call_output\",\"output\":\"\(text)\"}}"
  }

  @Test func `a turn that has been running for megabytes of output is still working`() throws {
    let filler = toolOutput(String(repeating: "x", count: 1000))
    let path = try rollout(
      thread,
      events: [event("task_started", at: "08:01:00")] + Array(repeating: filler, count: 6000))

    #expect(adapter(open: [5100: [path]]).sessions(in: .of(codex)).first?.state == .working)
  }

  @Test func `tool output that merely quotes a turn event does not end the turn`() throws {
    let quoting = toolOutput("see {\\\"type\\\":\\\"task_complete\\\"} in the fixture")
    let path = try rollout(thread, events: [event("task_started", at: "08:01:00"), quoting])

    #expect(adapter(open: [5100: [path]]).sessions(in: .of(codex)).first?.state == .working)
  }

  @Test func `with several rollouts open, the one started first is the Session's own thread`()
    throws
  {
    let helper = "33333333-aaaa-7bbb-8ccc-000000000002"
    let main = try rollout(thread, startedAt: "2026-01-05T08-00-00", events: [])
    let spawned = try rollout(helper, startedAt: "2026-01-05T08-30-00", events: [])

    let session = try #require(
      adapter(open: [5100: [spawned, main]]).sessions(in: .of(codex)).first)

    #expect(session.id.value == thread)
  }

  @Test func `a resumed thread is found on disk when its rollout is not open`() throws {
    _ = try rollout(thread, events: [event("task_complete", at: "08:02:00")])
    let resumed = ProcessRecord.make(
      5100, path: "/opt/tools/bin/codex", arguments: ["codex", "resume", thread])

    let session = try #require(adapter().sessions(in: .of(resumed)).first)

    #expect(session.id.value == thread)
    #expect(session.state == .idle)
  }

  @Test func `resuming does not search unchanged rollout names on every look`() throws {
    let resumed = ProcessRecord.make(
      5100, path: codex.executablePath, arguments: ["codex", "resume", thread])
    for number in 0..<300 {
      try home.file(".codex/sessions/2026/01/05/rollout-other-\(number).jsonl", "")
    }
    let adapter = adapter()
    func cost(_ reader: CodexAdapter) -> UInt64 {
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      let session = reader.sessions(in: .of(resumed)).first
      let elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
      #expect(session?.state == .unknown)
      return elapsed
    }
    _ = cost(adapter)
    var cold = [UInt64]()
    var warm = [UInt64]()
    for _ in 0..<9 {
      cold.append(cost(self.adapter()))
      warm.append(cost(adapter))
    }
    #expect(warm.sorted()[4] * 2 < cold.sorted()[4])

    let path = try rollout(thread, events: [event("task_started", at: "08:01:00")])
    #expect(adapter.sessions(in: .of(resumed)).first?.state == .working)
    try append([event("task_complete", at: "08:03:00")], to: path)
    #expect(adapter.sessions(in: .of(resumed)).first?.state == .idle)
    try FileManager.default.removeItem(atPath: path)
    #expect(adapter.sessions(in: .of(resumed)).first?.state == .unknown)
  }

  @Test func `an open rollout overrides an earlier search even when the PID is reused`() throws {
    final class Files: OpenFileListing {
      let paths = Mutex<[String]>([])
      func openFiles(of pid: Int32) -> [String] { paths.withLock { $0 } }
      func firstMappedFile(of pid: Int32, where matches: (String) -> Bool) -> String? { nil }
    }
    let files = Files()
    let adapter = CodexAdapter(home: home.url, projects: DirectoryIsProject(), openFiles: files)
    let arguments = ["codex", "resume", thread]
    let first = ProcessRecord.make(5100, path: codex.executablePath, arguments: arguments)
    let next = ProcessRecord.make(
      5100, path: codex.executablePath, arguments: arguments, startedAfter: 10)
    let other = "33333333-aaaa-7bbb-8ccc-000000000002"
    let path = try rollout(other, events: [event("task_started", at: "08:01:00")])
    _ = try rollout(thread, events: [event("task_complete", at: "08:02:00")])
    #expect(adapter.sessions(in: .of(first)).first?.state == .idle)
    files.paths.withLock { $0 = [path] }
    for process in [first, next] {
      let session = try #require(adapter.sessions(in: .of(process)).first)
      #expect(session.root == process.key)
      #expect(session.id.value == other)
      #expect(session.state == .working)
    }
    files.paths.withLock { $0 = [] }
    #expect(adapter.sessions(in: .of(next)).first?.state == .idle)
  }

  func append(_ lines: [String], to path: String) throws {
    let handle = try #require(FileHandle(forWritingAtPath: path))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((lines.joined(separator: "\n") + "\n").utf8))
  }

  @Test func `a rollout that did not grow is not read a second time`() throws {
    let path = try rollout(thread, events: [event("task_started", at: "08:01:00")])
    let adapter = adapter(open: [5100: [path]])
    #expect(adapter.sessions(in: .of(codex)).first?.state == .working)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path) }

    #expect(adapter.sessions(in: .of(codex)).first?.state == .working)
  }

  @Test func `when a rollout grows, what was appended decides the state`() throws {
    let path = try rollout(thread, events: [event("task_started", at: "08:01:00")])
    let adapter = adapter(open: [5100: [path]])
    #expect(adapter.sessions(in: .of(codex)).first?.state == .working)

    try append([toolOutput("x"), event("task_complete", at: "08:09:00")], to: path)
    let session = try #require(adapter.sessions(in: .of(codex)).first)

    #expect(session.state == .idle)
    #expect(session.lastActivityAt == (try Date("2026-01-05T08:09:00Z", strategy: .iso8601)))
  }

  @Test func `only what was appended to a rollout is read`() throws {
    let started = event("task_started", at: "08:01:00")
    let path = try rollout(thread, events: [started])
    let adapter = adapter(open: [5100: [path]])
    #expect(adapter.sessions(in: .of(codex)).first?.state == .working)

    // Blank out the turn event that was already read, then let the file grow. Reading the
    // whole file again would no longer find a turn.
    let original = try String(contentsOfFile: path, encoding: .utf8)
    let blanked = original.replacingOccurrences(
      of: started, with: String(repeating: " ", count: started.utf8.count))
    try Data(blanked.utf8).write(to: URL(fileURLWithPath: path))
    try append([toolOutput("more output", at: "08:03:00")], to: path)
    let session = try #require(adapter.sessions(in: .of(codex)).first)

    #expect(session.state == .working)
    #expect(session.lastActivityAt == (try Date("2026-01-05T08:03:00Z", strategy: .iso8601)))
  }

  @Test func `a rollout that became shorter is read from the start`() throws {
    let path = try rollout(
      thread,
      events: [
        event("task_started", at: "08:01:00"), toolOutput(String(repeating: "x", count: 500)),
      ])
    let adapter = adapter(open: [5100: [path]])
    #expect(adapter.sessions(in: .of(codex)).first?.state == .working)

    _ = try rollout(thread, events: [event("task_complete", at: "08:02:00")])

    #expect(adapter.sessions(in: .of(codex)).first?.state == .idle)
  }

  @Test func `thread names are read again only when the index changes`() throws {
    let path = try rollout(thread, events: [])
    let index = try home.file(
      ".codex/session_index.jsonl", "{\"id\":\"\(thread)\",\"thread_name\":\"First name\"}\n")
    let adapter = adapter(open: [5100: [path]])
    #expect(adapter.sessions(in: .of(codex)).first?.title == "First name")

    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: index.path)
    #expect(adapter.sessions(in: .of(codex)).first?.title == "First name")
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: index.path)

    try home.file(
      ".codex/session_index.jsonl",
      "{\"id\":\"\(thread)\",\"thread_name\":\"A second, longer name\"}\n")
    #expect(adapter.sessions(in: .of(codex)).first?.title == "A second, longer name")
  }

  @Test func `a Codex process without a thread and without a terminal is not a Session`() {
    let daemon = ProcessRecord.make(
      5200, path: "/opt/tools/bin/codex", arguments: ["codex", "app-server"], terminal: false)

    #expect(adapter().sessions(in: .of(daemon)).isEmpty)
  }

  @Test func `a Codex process on a terminal without a thread is a Session in unknown state`()
    throws
  {
    let session = try #require(adapter().sessions(in: .of(codex)).first)

    #expect(session.id == SessionID(harness: .codex, value: "pid-5100"))
    #expect(session.state == .unknown)
    #expect(session.resumeCommand == nil)
  }

  @Test func `a helper started by a Codex Session is not a Session of its own`() throws {
    let path = try rollout(thread, events: [])
    let helper = ProcessRecord.make(
      5300, parent: 5100, path: "/opt/tools/bin/codex", arguments: ["codex", "sandbox"])

    let sessions = adapter(open: [5100: [path]]).sessions(in: .of(codex, helper))

    #expect(sessions.map(\.root.pid) == [5100])
  }

  /// macOS lists it until whoever has started it asks how it ended.
  @Test func `a Codex that has ended is not a Session any more`() {
    let ended = ProcessRecord.make(
      5100, path: codex.executablePath, arguments: codex.arguments, zombie: true)

    #expect(adapter().sessions(in: .of(ended)).isEmpty)
  }

  /// npm writes what it was asked to run over its own command line.
  @Test func `the npx that has started Codex is not another one`() throws {
    let path = try rollout(thread, events: [])
    let runner = ProcessRecord.make(
      5000, path: "/opt/bin/node", arguments: ["npm exec @openai/codex"])
    let script = ProcessRecord.make(
      5001, parent: 5000, path: "/opt/bin/node", arguments: ["node", "/work/.bin/codex"])
    let codex = ProcessRecord.make(
      5100, parent: 5001, path: "/work/vendor/codex/codex", arguments: ["/work/vendor/codex/codex"])

    let sessions = adapter(open: [5100: [path]]).sessions(in: .of(runner, script, codex))

    #expect(sessions.map(\.root.pid) == [5100])
  }

  @Test func `a rollout that cannot be read degrades to unknown instead of failing`() throws {
    let path = try home.file(
      ".codex/sessions/2026/01/05/rollout-2026-01-05T08-00-00-\(thread).jsonl",
      "not json at all\n{\"half\": \n"
    ).path

    let session = try #require(adapter(open: [5100: [path]]).sessions(in: .of(codex)).first)

    #expect(session.id.value == thread)
    #expect(session.state == .unknown)
    #expect(session.lastActivityAt == nil)
  }
}

struct LibprocOpenFilesTests {
  @Test func `a file the current process holds open is listed`() throws {
    let scratch = try TemporaryDirectory()
    let file = try scratch.file("held-open.txt", "x")
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }

    #expect(LibprocOpenFiles().openFiles(of: getpid()).contains(file.path))
  }

  @Test func `a process that does not exist has no open files`() throws {
    let child = try Helper.sleeping(seconds: 0)
    child.waitUntilExit()

    #expect(LibprocOpenFiles().openFiles(of: child.processIdentifier).isEmpty)
  }
}
