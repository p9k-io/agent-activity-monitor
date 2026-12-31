import Foundation
import Testing

@testable import AAMPlatform

/// Reads databases made here, with made-up conversations.
struct OpenCodeDatabaseTests {
  let home: OpenCodeHome
  let database: OpenCodeDatabase

  init() throws {
    home = try OpenCodeHome()
    database = OpenCodeDatabase(url: home.file)
  }

  func after(_ seconds: Double) -> Date { epoch.addingTimeInterval(seconds) }

  // MARK: Answers

  @Test func `a new descendant changes activity immediately even when its parent is untouched`()
    throws
  {
    try home.add("ses_top", busy: 10, idle: 20)
    try home.add("ses_child", parent: "ses_top", busy: 30)
    for _ in 0..<2 {
      #expect(database.look { try $0.activity(of: "ses_top") }?.lastWorkedAt == after(30))
    }
    try home.add("ses_grandchild", parent: "ses_child", idle: 45)
    #expect(database.look { try $0.activity(of: "ses_top") }?.lastWorkedAt == after(45))
    try home.change("DELETE FROM session_v2 WHERE id = 'ses_grandchild'")
    #expect(database.look { try $0.activity(of: "ses_top") }?.lastWorkedAt == after(30))
  }

  @Test func `an escaped question among large tool results still counts`() throws {
    try home.add("ses_a")
    try home.addMessage(of: "ses_a", tools: [("read", "completed"), ("question", "running")])
    try home.change(
      """
      UPDATE session_part SET data = json_set(data, '$.output', hex(zeroblob(500000)))
      WHERE ordinal = 0;
      UPDATE session_part SET data = replace(data, 'question', 'qu\\u0065stion')
      WHERE ordinal = 1;
      """)
    #expect(database.look { try $0.isAsking("ses_a") } == true)
  }

  @Test func `the next look sees changed runs and questions even with unchanged timestamps`() throws
  {
    try home.add("ses_a", busy: 10, claimed: 10)
    try home.addMessage(of: "ses_a", tools: [("question", "running")])
    for _ in 0..<2 {
      #expect(database.look { try $0.runs() } == ["ses_a": after(10)])
      #expect(database.look { try $0.isAsking("ses_a") } == true)
    }
    try home.change("UPDATE session_v2 SET time_suspended = NULL")
    try home.addMessage(of: "ses_a", tools: [("question", "completed")])
    #expect(database.look { try $0.runs() } == [:])
    #expect(database.look { try $0.isAsking("ses_a") } == false)
  }

  @Test func `conversations are found by their identifiers`() throws {
    try home.add(
      "ses_a", in: "/work/alpha", title: "Fix the login", busy: 10, idle: 30, written: 20)
    try home.add("ses_b", in: "/work/beta", written: 7)
    try home.add("ses_c", in: "/work/gamma", title: "")

    let found = try #require(database.look { try $0.conversations(["ses_a", "ses_b", "ses_x"]) })

    #expect(
      found == [
        "ses_a": .init(
          id: "ses_a", directory: "/work/alpha", title: "Fix the login", changedAt: after(30)),
        "ses_b": .init(id: "ses_b", directory: "/work/beta", title: nil, changedAt: after(7)),
      ])
    #expect(database.look { try $0.conversations(["ses_c"]).values.map(\.title) } == [nil])
    #expect(database.look { try $0.conversations([]) } == [:])
  }

  @Test func `an agent's conversation leads to the one at the top`() throws {
    try home.add("ses_top")
    try home.add("ses_agent", parent: "ses_top")
    try home.add("ses_below", parent: "ses_agent")
    try home.add("ses_lost", parent: "ses_gone")
    try home.add("ses_ring", parent: "ses_ring")

    let ids: Set = ["ses_top", "ses_agent", "ses_below", "ses_lost", "ses_ring", "ses_x"]
    // Asked twice, because the answer is kept.
    for _ in 1...2 {
      #expect(
        database.look { try $0.tops(of: ids) }
          == ["ses_top": "ses_top", "ses_agent": "ses_top", "ses_below": "ses_top"])
    }
    // One that is not there yet is not taken for one that never comes.
    try home.add("ses_x", parent: "ses_below")
    #expect(database.look { try $0.tops(of: ["ses_x"]) } == ["ses_x": "ses_top"])
  }

  /// Nothing the database holds may keep a look from ending.
  @Test func `conversations that are below each other have an activity as well`() throws {
    try home.add("ses_ring", parent: "ses_other", busy: 10, idle: 20)
    try home.add("ses_other", parent: "ses_ring", busy: 40, idle: 30)

    let activity = try #require(database.look { try $0.activity(of: "ses_ring") })

    #expect(activity.lastBegunAt == after(40))
    #expect(activity.lastWorkedAt == after(40))
  }

  @Test func `activity is that of a conversation with everything below it`() throws {
    try home.add("ses_top", busy: 10, idle: 20, written: 25)
    try home.add("ses_agent", parent: "ses_top", busy: 40, idle: 30)
    try home.add("ses_below", parent: "ses_agent", idle: 50, written: 90)
    try home.add("ses_other", busy: 500, idle: 600)
    try home.add("ses_new", written: 7)

    let found = database.look { try $0.activity(of: "ses_top") }
    #expect(
      found == .init(lastBegunAt: after(40), lastWorkedAt: after(50), lastWrittenAt: after(90)))
    let new = database.look { try $0.activity(of: "ses_new") }
    #expect(new == .init(lastBegunAt: nil, lastWorkedAt: nil, lastWrittenAt: after(7)))
  }

  @Test func `a run that is not over is found with its beginning`() throws {
    try home.add("ses_idle", busy: 10, idle: 20)
    try home.add("ses_runs", busy: 30, idle: 20, claimed: 30)
    // Taken over by a server that started later: only the beginning is written anew.
    try home.add("ses_taken", busy: 80, claimed: 40)
    // Taken on a moment ago, and its beginning still says when the run before it began.
    try home.add("ses_next", busy: 10, idle: 20, claimed: 50)
    try home.add("ses_first", claimed: 60)

    let runs = try #require(database.look { try $0.runs() })

    #expect(
      runs == [
        "ses_runs": after(30), "ses_taken": after(80), "ses_next": after(50),
        "ses_first": after(60),
      ])
  }

  @Test func `a question is open while the last answer has it running`() throws {
    for id in ["ses_asks", "ses_answered", "ses_moved_on", "ses_works", "ses_silent", "ses_odd"] {
      try home.add(id)
    }
    try home.addMessage(of: "ses_asks", tools: [("read", "completed"), ("question", "running")])
    try home.addMessage(of: "ses_asks", type: "user")
    try home.addMessage(of: "ses_answered", tools: [("question", "completed")])
    try home.addMessage(of: "ses_moved_on", tools: [("question", "running")])
    try home.addMessage(of: "ses_moved_on", tools: [("shell", "running")])
    try home.addMessage(of: "ses_works", tools: [("shell", "running")])
    try home.addMessage(of: "ses_odd", tools: [("shell", "completed"), ("question", "running")])
    try home.change(
      "UPDATE session_part SET data = 'not JSON' WHERE session_id = 'ses_odd' AND ordinal = 0")

    func isAsking(_ id: String) -> Bool? { database.look { try $0.isAsking(id) } }

    #expect(isAsking("ses_asks") == true)
    #expect(isAsking("ses_odd") == true)
    for id in ["ses_answered", "ses_moved_on", "ses_works", "ses_silent"] {
      #expect(isAsking(id) == false, "\(id)")
    }
  }

  @Test func `conversations at the top that changed since a moment are listed`() throws {
    try home.add("ses_old", written: 10)
    try home.add("ses_then", written: 20)
    try home.add("ses_new", in: "/work/beta", title: "Fix the login", written: 30)
    try home.add("ses_agent", parent: "ses_old", written: 40)

    let found = try #require(database.look { try $0.conversations(changedSince: after(20)) })

    #expect(Set(found.map(\.id)) == ["ses_then", "ses_new"])
    #expect(found.first { $0.id == "ses_new" }?.title == "Fix the login")
    #expect(found.first { $0.id == "ses_new" }?.directory == "/work/beta")
  }

  /// Whether there is the index that makes it quick or not.
  @Test(arguments: OpenCodeHome.otherTimes.keys.sorted(), [true, false])
  func `one of which nobody can read when it changed may have changed since`(
    form: String, hasIndex: Bool
  ) throws {
    if !hasIndex { try home.change("DROP INDEX session_v2_parent_time_updated_idx") }
    for id in ["ses_a", "ses_b"] { try home.add(id, busy: 5, idle: 10) }
    try home.add("ses_agent", parent: "ses_b", written: 10)
    try home.hideTimes(of: "ses_a", "ses_agent", as: form)

    let found = try #require(database.look { try $0.conversations(changedSince: after(20)) })

    #expect(found.map(\.id) == ["ses_a"])
    // What else is known of it still is.
    #expect(found.first?.changedAt == after(10))
  }

  /// Whether there is the index that makes it quick or not.
  @Test(arguments: [true, false])
  func `the last conversation at the top of a folder is the one written last`(hasIndex: Bool) throws
  {
    if !hasIndex { try home.change("DROP INDEX session_v2_parent_time_updated_idx") }
    try home.add("ses_old", busy: 10, idle: 20)
    try home.add("ses_last", busy: 5, idle: 6, written: 30)
    try home.add("ses_agent", parent: "ses_last", written: 40)
    try home.add("ses_there", in: "/work/alpha/app", written: 50)

    #expect(database.look { try $0.last(in: "/work/alpha") } == "ses_last")
    #expect(database.look { try $0.last(in: "/work/beta") } == .some(nil))
  }

  @Test func `the session of Claude Code a conversation goes on in is told both ways`() throws {
    try home.setClaudeSession("uuid-1", of: "ses_a")
    try home.setClaudeSession("uuid-2", of: "ses_b")
    try home.change(
      """
      INSERT INTO kv VALUES ('other:sessions/ses_a', '{"claudeSessionID":"uuid-9"}');
      INSERT INTO kv VALUES ('\(OpenCodeDatabase.claudeKeys)ses_c', 'not JSON');
      INSERT INTO kv VALUES ('\(OpenCodeDatabase.claudeKeys)ses_d', '{"claudeSessionID":7}');
      """)

    let ids: Set = ["ses_a", "ses_c", "ses_d", "ses_x"]
    #expect(database.look { try $0.claudeSessions(of: ids) } == ["ses_a": ["uuid-1"]])
    #expect(
      database.look { try $0.claudeSessions() } == ["ses_a": ["uuid-1"], "ses_b": ["uuid-2"]])
  }

  /// What the plugin notes about a conversation is long, and every look asks for dozens of them.
  @Test func `a note of the plugin is gone through again only when it is another one`() throws {
    let more = String(repeating: #"{"kind":"step","parts":[1,2,3]},"#, count: 1000) + "{}"
    let ids = (0..<40).map { "ses_\($0)" }
    for id in ids {
      try Database(url: home.file).run(
        "INSERT INTO kv VALUES (?, ?)", .text(OpenCodeDatabase.claudeKeys + id),
        .text(#"{"more":[\#(more)],"claudeSessionID":"uuid-\#(id)"}"#))
    }

    let times = try (0..<10).map { _ in
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      let found = try #require(database.look { try $0.claudeSessions(of: Set(ids)) })
      #expect(found.count == 40)
      return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
    }

    #expect(times.dropFirst().min()! * 3 < times[0])
  }

  @Test func `a conversation that goes on in another session of Claude Code is told so`() throws {
    func sessions() -> [String: Set<String>]? {
      database.look { try $0.claudeSessions(of: ["ses_a"]) }
    }
    #expect(sessions() == [:])

    // As long as the one before, so that only the text itself tells them apart.
    for uuid in ["uuid-1", "uuid-2", "uuid-1"] {
      try home.setClaudeSession(uuid, of: "ses_a")
      #expect(sessions() == ["ses_a": [uuid]])
    }
    try home.change("UPDATE kv SET value = 'not JSON'")
    #expect(sessions() == [:])
    try home.setClaudeSession("uuid-1", of: "ses_a")
    #expect(sessions() == ["ses_a": ["uuid-1"]])
    try home.change("DELETE FROM kv")
    #expect(sessions() == [:])
  }

  @Test func `times that cannot be real are not known`() throws {
    try home.add("ses_a")
    for value in ["-1", "0", "9223372036854775807", "'soon'", "NULL"] {
      try home.change("UPDATE session_v2 SET time_busy = \(value), time_idle = \(value)")
      let found = try #require(database.look { try $0.activity(of: "ses_a") })
      #expect(found.lastWorkedAt == nil, "\(value)")
    }
  }

  /// The latest of several times says nothing while one of them may be later.
  @Test(arguments: OpenCodeHome.otherTimes.keys.sorted())
  func `when something was last written is not known once one of the times cannot be real`(
    form: String
  ) throws {
    let family = ["ses_a", "ses_agent", "ses_below"]
    func written(in id: String) throws -> Date? {
      try #require(database.look { try $0.activity(of: id) }).lastWrittenAt
    }
    for hidden in family {
      try home.change("DELETE FROM session_v2")
      try home.add("ses_a", busy: 10, idle: 20)
      try home.add("ses_agent", parent: "ses_a", idle: 30)
      try home.add("ses_below", parent: "ses_agent", idle: 40)
      try home.add("ses_b", idle: 50)
      #expect(try written(in: "ses_a") == after(40))

      try home.hideTimes(of: hidden, as: form)

      #expect(try written(in: "ses_a") == nil, "\(hidden)")
      #expect(try written(in: "ses_b") == after(50))
    }
  }

  /// SQLite leaves it out of the least and of the greatest one.
  @Test func `a time that is missing cannot be real either`() throws {
    let home = try OpenCodeHome(
      schema: OpenCodeHome.schema.replacing("time_updated integer NOT NULL", with: "time_updated"))
    let database = OpenCodeDatabase(url: home.file)
    try home.add("ses_a", busy: 10, idle: 20)
    try home.add("ses_agent", parent: "ses_a", idle: 30)
    try home.add("ses_below", parent: "ses_agent", idle: 40)
    try home.hideTimes(of: "ses_a", as: "NULL")

    for id in ["ses_a", "ses_agent"] {
      let written = try #require(database.look { try $0.activity(of: id) }).lastWrittenAt
      #expect(written == (id == "ses_a" ? nil : after(40)))
    }
    try home.change("DELETE FROM session_v2 WHERE id = 'ses_below'")
    #expect(try #require(database.look { try $0.activity(of: "ses_a") }).lastWrittenAt == nil)
  }

  // MARK: Failures

  @Test(arguments: [
    "session_v2.parent_id", "session_v2.directory", "session_v2.title",
    "session_v2.time_updated", "session_v2.time_busy", "session_v2.time_idle",
    "session_v2.time_suspended", "session_message.type", "session_message.seq",
    "session_part.type", "session_part.data",
  ])
  func `a database without one of the columns is not read`(column: String) throws {
    try home.add("ses_a")
    let parts = column.split(separator: ".")
    try home.change(
      """
      DROP INDEX session_v2_parent_time_updated_idx; DROP INDEX session_v2_time_suspended_idx;
      DROP INDEX session_message_session_type_seq_idx;
      ALTER TABLE \(parts[0]) RENAME COLUMN \(parts[1]) TO other
      """)

    #expect(database.look { try $0.conversations(["ses_a"]) } == nil)

    // A new version may bring it back, and nobody starts the app again for that.
    try home.change("ALTER TABLE \(parts[0]) RENAME COLUMN other TO \(parts[1])")
    #expect(database.look { try $0.conversations(["ses_a"]).count } == 1)
  }

  @Test func `without the table of the plugin only its answers are missing`() throws {
    try home.add("ses_a")
    try home.setClaudeSession("uuid-1", of: "ses_a")
    #expect(database.look { try $0.claudeSessions() } == ["ses_a": ["uuid-1"]])
    try home.change("DROP TABLE kv")

    // Whoever has the file open does not know yet. It is opened again for the next look.
    #expect(database.look { try $0.claudeSessions() } == nil)
    #expect(database.look { try $0.claudeSessions() } == [:])
    #expect(database.look { try $0.conversations(["ses_a"]).count } == 1)
    #expect(database.look { try $0.claudeSessions(of: ["ses_a"]) } == [:])
  }

  @Test func `a file that is not there is not made, and is read once it is`() throws {
    let place = home.folder.appendingPathComponent("new.db")
    let database = OpenCodeDatabase(url: place)

    #expect(database.look { try $0.runs() } == nil)
    #expect(try home.files().keys.contains { $0.hasPrefix("new.db") } == false)

    try FileManager.default.copyItem(at: home.file, to: place)
    #expect(database.look { try $0.runs() } == [:])
  }

  @Test func `a file somebody holds is given up on quickly, and read once it is let go`() throws {
    try home.add("ses_a")
    let owner = try Database(url: home.file)
    try owner.execute("PRAGMA journal_mode = DELETE; BEGIN EXCLUSIVE")

    let clock = ContinuousClock()
    let waited = clock.measure {
      #expect(database.look { try $0.conversations(["ses_a"]) } == nil)
    }
    #expect(waited < .seconds(1))

    try owner.execute("COMMIT")
    #expect(database.look { try $0.conversations(["ses_a"]).count } == 1)
  }

  @Test func `a file put in the place of another is read, unless it is damaged`() throws {
    try home.add("ses_a")
    try home.change("PRAGMA journal_mode = DELETE")
    #expect(database.look { try $0.conversations(["ses_a"]).count } == 1)
    func replace(with data: Data) throws {
      // Moved over the other one, which a reader that has it open does not notice.
      try data.write(to: home.file, options: .atomic)
    }

    try replace(with: Data(repeating: 7, count: 100_000))
    #expect(database.look { try $0.conversations(["ses_a"]) } == nil)

    let other = try OpenCodeHome()
    try other.add("ses_b")
    try other.change("PRAGMA journal_mode = DELETE")
    try replace(with: try Data(contentsOf: other.file))
    #expect(database.look { try $0.conversations(["ses_a", "ses_b"]).keys.sorted() } == ["ses_b"])

    try home.add("ses_c")
    let next = try Data(contentsOf: home.file)
    try replace(with: try Data(contentsOf: other.file))
    #expect(database.look { try $0.conversations(["ses_b", "ses_c"]).count } == 1)
    try replace(with: next)
    #expect(database.look { try $0.conversations(["ses_b", "ses_c"]).count } == 2)
  }

  @Test func `a question that fails takes only its look with it`() throws {
    try home.add("ses_a")
    struct Failure: Error {}

    #expect(database.look { _ -> Int in throw Failure() } == nil)
    #expect(database.look { try $0.conversations(["ses_a"]).count } == 1)
  }

  // MARK: Leaving the file alone

  @Test func `reading changes nothing, whether the owner has the file open or not`() throws {
    try home.add("ses_a", busy: 10, claimed: 10)
    try home.addMessage(of: "ses_a", tools: [("question", "running")])
    let before = try Data(contentsOf: home.file)

    let owner = try Database(url: home.file)
    try owner.execute("UPDATE session_v2 SET title = 'Fix the login'")
    let log = try #require(try home.files()["opencode.db-wal"])
    #expect(!log.isEmpty)
    #expect(database.look { try $0.conversations(["ses_a"])["ses_a"]?.title } == "Fix the login")
    #expect(database.look { try $0.isAsking("ses_a") } == true)
    #expect(database.look { try $0.runs().count } == 1)

    let files = try home.files()
    #expect(files.keys.sorted() == ["opencode.db", "opencode.db-shm", "opencode.db-wal"])
    #expect(files["opencode.db"] == before)
    #expect(files["opencode.db-wal"] == log)
  }

  @Test func `a file whose log is gone is read, and only the two files beside it appear`() throws {
    try home.add("ses_a")
    for name in try home.files().keys where name != "opencode.db" {
      try FileManager.default.removeItem(at: home.folder.appendingPathComponent(name))
    }
    let before = try home.files()

    #expect(database.look { try $0.conversations(["ses_a"]).count } == 1)

    let after = try home.files()
    #expect(after["opencode.db"] == before["opencode.db"])
    #expect(after["opencode.db-wal"]?.isEmpty == true)
    #expect(Set(after.keys).isSubset(of: ["opencode.db", "opencode.db-shm", "opencode.db-wal"]))
  }

  @Test func `a log nobody finished stays as it is, also once the file is closed`() throws {
    try home.add("ses_a")
    let owner = try Database(url: home.file)
    try owner.execute("UPDATE session_v2 SET title = 'Fix the login'")
    // The files as a program that crashed leaves them behind.
    let crashed = try home.scratch.directory("crashed")
    for (name, data) in try home.files() where name != "opencode.db-shm" {
      try data.write(to: crashed.appendingPathComponent(name))
    }
    let file = crashed.appendingPathComponent("opencode.db")
    let log = crashed.appendingPathComponent("opencode.db-wal")
    let before = (try Data(contentsOf: file), try Data(contentsOf: log))

    do {
      let reader = OpenCodeDatabase(url: file)
      #expect(reader.look { try $0.conversations(["ses_a"])["ses_a"]?.title } == "Fix the login")
    }

    #expect(try Data(contentsOf: file) == before.0)
    #expect(try Data(contentsOf: log) == before.1)
  }

  @Test func `nothing of a look goes on after it, so the owner can tidy up`() throws {
    try home.add("ses_a")
    #expect(database.look { try $0.runs() } == [:])

    // Emptying the log works only while nobody reads.
    let blocked = try Database(url: home.file, patience: .milliseconds(50))
      .rows("PRAGMA wal_checkpoint(TRUNCATE)") { $0.integer(0) }

    #expect(blocked == [0])
    #expect(try home.files()["opencode.db-wal"]?.isEmpty == true)
  }
}
