import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// OpenCode can give Claude Code another folder than its own, or several, one for each account. It
/// notes for each of them which session a conversation goes on in. Everything here is made up.
struct OpenCodeClaudeFoldersTests {
  typealias Scene = OpenCodeScene

  static let (first, second, third) = (
    "00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000002",
    "00000000-0000-4000-8000-000000000003"
  )
  static let (work, home) = ("/home/someone/.claude-work", "/home/someone/.claude-home")

  let scene: OpenCodeScene
  let database: OpenCodeDatabase
  var home: OpenCodeHome { scene.home }

  init() throws {
    scene = try OpenCodeScene()
    database = OpenCodeDatabase(url: scene.home.file)
  }

  private func sessions(of ids: Set<String>) -> [String: Set<String>]? {
    database.look { try $0.claudeSessions(of: ids) }
  }

  private func allSessions() -> [String: Set<String>]? {
    database.look { try $0.claudeSessions() }
  }

  // MARK: What the database tells

  @Test func `there is a session for each folder, and they are told both ways`() throws {
    try home.setClaudeSession("uuid-1", of: "ses_a")
    try home.setClaudeSession("uuid-2", of: "ses_a", in: Self.work)
    // A conversation ends at the first colon, whatever the folder is called.
    try home.setClaudeSession("uuid-3", of: "ses_a", in: "/home/someone/one:two")
    try home.setClaudeSession("uuid-4", of: "ses_b", in: Self.work)

    #expect(sessions(of: ["ses_a", "ses_x"]) == ["ses_a": ["uuid-1", "uuid-2", "uuid-3"]])
    #expect(sessions(of: ["ses_b"]) == ["ses_b": ["uuid-4"]])
    #expect(allSessions() == ["ses_a": ["uuid-1", "uuid-2", "uuid-3"], "ses_b": ["uuid-4"]])
  }

  @Test(arguments: ["ses_a1", "ses_a9", "ses_aa", "ses_aZ", "ses_a-", "ses_a_", "ses_", "ses"])
  func `conversations that begin alike keep their notes to themselves`(other: String) throws {
    for (number, id) in ["ses_a", other].enumerated() {
      try home.setClaudeSession("uuid-\(number)", of: id)
      try home.setClaudeSession("uuid-\(number)-work", of: id, in: Self.work)
    }
    let (own, others): (Set, Set) = (["uuid-0", "uuid-0-work"], ["uuid-1", "uuid-1-work"])

    #expect(sessions(of: ["ses_a"]) == ["ses_a": own])
    #expect(sessions(of: [other]) == [other: others])
    #expect(sessions(of: ["ses_a", other]) == ["ses_a": own, other: others])
    #expect(allSessions() == ["ses_a": own, other: others])
  }

  @Test func `a note that changes, comes or goes is seen at the next look`() throws {
    try home.setClaudeSession("uuid-1", of: "ses_a", in: Self.home)
    try home.setClaudeSession("uuid-2", of: "ses_a", in: Self.work)
    #expect(sessions(of: ["ses_a"]) == ["ses_a": ["uuid-1", "uuid-2"]])

    // As long as the one before, so that only the text itself tells them apart.
    try home.setClaudeSession("uuid-3", of: "ses_a", in: Self.work)
    #expect(sessions(of: ["ses_a"]) == ["ses_a": ["uuid-1", "uuid-3"]])
    try home.setClaudeSession("uuid-4", of: "ses_a")
    #expect(sessions(of: ["ses_a"]) == ["ses_a": ["uuid-1", "uuid-3", "uuid-4"]])
    try home.change("DELETE FROM kv WHERE key LIKE '%:\(Self.home)'")
    #expect(sessions(of: ["ses_a"]) == ["ses_a": ["uuid-3", "uuid-4"]])
    // One that cannot be read says nothing about the others.
    try home.change("UPDATE kv SET value = 'not JSON' WHERE key LIKE '%:\(Self.work)'")
    #expect(sessions(of: ["ses_a"]) == ["ses_a": ["uuid-4"]])
    #expect(allSessions() == ["ses_a": ["uuid-4"]])
  }

  /// To go through all notes takes a hundred times as long here.
  @Test func `how many other notes there are makes no difference`() throws {
    try home.setClaudeSession("uuid-1", of: "ses_a", in: Self.work)
    func time() -> UInt64 {
      (0..<20).map { _ in
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        #expect(sessions(of: ["ses_a"]) == ["ses_a": ["uuid-1"]])
        return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
      }.min() ?? 0
    }
    let alone = time()
    try home.change(
      """
      WITH RECURSIVE number(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM number WHERE n < 30000)
      INSERT INTO kv SELECT '\(OpenCodeDatabase.claudeKeys)ses_' || n || ':\(Self.work)', '{}'
      FROM number
      """)

    #expect(time() < alone * 5)
  }

  // MARK: What follows from it

  @Test func `each Claude Code that goes on for a conversation belongs to it`() throws {
    try home.add("ses_a", busy: 990, claimed: 990)
    try home.add("ses_b", in: "/work/beta", busy: 990, claimed: 990)
    try home.setClaudeSession(Self.first, of: "ses_a", in: Self.work)
    try home.setClaudeSession(Self.second, of: "ses_a", in: Self.home)
    try home.setClaudeSession(Self.third, of: "ses_b", in: Self.work)
    var memory = Memory.empty

    let reading = scene.look(
      [
        Scene.window(10, ["--session", "ses_a"]), Scene.service(20),
        Scene.claude(30, "--resume", Self.first, below: 20, at: 600),
        Scene.claude(31, "--resume", Self.second, below: 20, at: 600),
        Scene.claude(32, "--resume", Self.third, below: 20, at: 600),
        // What they have started and let go carries the session and nothing else.
        Scene.tool(50, claude: Self.first, at: 700), Scene.tool(51, claude: Self.second, at: 700),
      ], remembering: &memory)

    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    let own = try #require(reading.inventory.session(owning: 10))
    #expect(own.processes.map(\.process.pid) == [10, 30, 31, 50, 51])
    #expect(own.session.markers[Scene.claudeMarker] == [Self.first, Self.second])
    #expect(reading.inventory.session(owning: 32)?.id.value == "ses_b")
  }

  @Test func `a window claims what goes on for another conversation it may show`() throws {
    try home.add("ses_a", busy: 200, idle: 300)
    try home.add("ses_next", busy: 400, idle: 500)
    try home.setClaudeSession(Self.first, of: "ses_next", in: Self.work)
    try home.setClaudeSession(Self.second, of: "ses_next", in: Self.home)

    let session = scene.read([
      Scene.window(10, ["--session", "ses_a"], at: 100), Scene.server(11, of: 10, at: 100),
    ]).session("ses_a")

    #expect(session?.mayShow?.id.value == "ses_next")
    #expect(session?.markers[Scene.claudeMarker] == [Self.first, Self.second])
  }

  /// Nobody needs to know which folders a person has, or which account is in one.
  @Test func `the folder is left where it is`() throws {
    try home.add("ses_a", busy: 990, claimed: 990)
    try home.setClaudeSession(Self.first, of: "ses_a", in: Self.work)
    var memory = Memory.empty
    let processes = [
      Scene.window(10, ["--session", "ses_a"]), Scene.service(20),
      Scene.claude(30, "--resume", Self.first, below: 20, at: 600),
    ]

    let reading = scene.look(processes, remembering: &memory)

    #expect(reading.inventory.session(owning: 30)?.id.value == "ses_a")
    for place: Any in [reading, memory, scene.adapter] {
      var text = ""
      dump(place, to: &text)
      #expect(text.contains("ses_a"))
      #expect(!text.contains(".claude-work"))
    }
  }
}
