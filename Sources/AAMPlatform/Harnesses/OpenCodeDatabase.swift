import Foundation

/// The database OpenCode keeps its conversations in.
///
/// It belongs to OpenCode and is only read. What its tables look like is not documented, so the
/// columns are checked first. No question asks for what a person or an agent wrote.
///
/// OpenCode calls a conversation a session. Each of its agents has one of its own, below the one
/// that started it, so only the conversation at the top is a Session.
final class OpenCodeDatabase: @unchecked Sendable {
  struct Conversation: Equatable {
    let id: String
    let directory: String
    let title: String?
    /// When something last happened in it, not counting what is below it.
    let changedAt: Date?
  }

  /// When something happened in a conversation or in one below it.
  struct Activity: Equatable {
    /// When a run last began.
    let lastBegunAt: Date?
    /// When a run last began or ended.
    let lastWorkedAt: Date?
    /// When anything was last written, by a person as well. Each of the conversations has such a
    /// time, so it is nil when one of these is no time that can be real: a new version of OpenCode
    /// may write them in another way.
    let lastWrittenAt: Date?
  }

  /// What the plugin for Claude Code puts before the identifier of a conversation. Behind that may
  /// be a colon and a folder. Nobody needs to know that one, so it never leaves the database.
  static let claudeKeys =
    "plugin:006f00700065006e0063006f00640065002e00700072006f00760069006400650072002e"
    + "0063006c0061007500640065002d006100670065006e0074:sessions/"

  /// How long to wait for somebody who holds the file. It costs a look less than an answer is
  /// worth, and the next look asks again.
  private static let patience = Duration.milliseconds(50)

  private static let columns = [
    "session_v2": [
      "id", "parent_id", "directory", "title", "time_updated", "time_busy", "time_idle",
      "time_suspended",
    ],
    "session_message": ["id", "session_id", "type", "seq"],
    "session_part": ["session_id", "message_id", "type", "data"],
  ]

  /// What the plugin for Claude Code notes about a conversation. It is long and hardly ever
  /// changes, and to understand it takes several times as long as to see that it has not.
  fileprivate struct Note {
    let text: [UInt8]
    /// The session of Claude Code that is in there, if there is one.
    let session: String?
  }

  fileprivate struct Connection {
    let database: Database
    let file: FileIdentity
    /// Whether plugins keep anything in it.
    let hasPlugins: Bool
    /// Whether a conversation can be put away in it.
    let hasArchive: Bool
  }

  private let url: URL
  /// Guards everything below. One look at a time, whoever calls.
  private let lock = NSLock()
  private var connection: Connection?
  /// The conversation at the top of each that the last look asked for. It never changes.
  private var tops: [String: String] = [:]
  /// What the plugin for Claude Code had noted about each conversation the last look asked for.
  private var notes: [String: [Note]] = [:]
  /// Valid only on the same read-only connection and the same SQLite snapshot.
  private var previous: (version: Int64, answers: Look.Found)?

  init(url: URL) {
    self.url = url
  }

  /// Answers questions, all from one moment. Nil when the database cannot be read, whatever the
  /// reason. The next look then begins anew, because the file may be another one by then.
  func look<T>(_ body: (Look) throws -> T) -> T? {
    lock.withLock {
      do {
        let connection = try connect()
        return try connection.database.transaction(.reading) {
          // Read the version inside the transaction. A change anywhere, including in an agent
          // below a conversation, invalidates the answers even if no timestamp has changed.
          let version = try connection.database.rows("PRAGMA main.data_version") {
            $0.integer(0)
          }.first
          let look = Look(
            connection: connection, knownTops: tops, knownNotes: notes,
            unchanged: version == previous?.version ? previous?.answers : nil)
          let answer = try body(look)
          tops = look.found.tops
          notes = look.found.notes
          previous = version.map { ($0, look.found) }
          return answer
        }
      } catch {
        connection = nil
        previous = nil
        tops = [:]
        return nil
      }
    }
  }

  private func connect() throws -> Connection {
    let file = FileIdentity(path: url.path)
    if let connection, connection.file == file { return connection }
    guard let file else { throw StoreError(description: "\(url.path): there is no such file") }
    let database = try Database(url: url, access: .readOnly, patience: Self.patience)
    previous = nil
    // The default page cache can evict the start of a large family before the look ends.
    try database.execute("PRAGMA cache_size = -8192")
    func has(_ columns: [String], in table: String) throws -> Bool {
      let there = try database.rows("SELECT name FROM pragma_table_info(?)", .text(table)) {
        $0.text(0)
      }
      return Set(columns).isSubset(of: there)
    }
    for (table, columns) in Self.columns where try !has(columns, in: table) {
      throw StoreError(description: "\(url.path): \(table) has another shape")
    }
    let opened = Connection(
      database: database, file: file, hasPlugins: try has(["key", "value"], in: "kv"),
      hasArchive: try has(["time_archived"], in: "session_v2"))
    connection = opened
    tops = [:]
    return opened
  }
}

extension OpenCodeDatabase {
  /// The questions that can be asked.
  struct Look {
    /// What one look has found out.
    fileprivate final class Found {
      /// Both are for the next look as well.
      var tops: [String: String] = [:]
      var notes: [String: [Note]] = [:]
      /// Reused only while SQLite reports the same snapshot.
      var activities: [String: Activity] = [:]
      var questions: [String: Bool] = [:]
      /// For this look alone.
      var last: [String: String?] = [:]
    }

    fileprivate let connection: Connection
    fileprivate let knownTops: [String: String]
    fileprivate let knownNotes: [String: [Note]]
    fileprivate let unchanged: Found?
    fileprivate let found = Found()

    private var database: Database { connection.database }

    /// The conversations with these identifiers. One that is not there is left out.
    func conversations(_ ids: Set<String>) throws -> [String: Conversation] {
      let found = try database.rows(
        """
        SELECT \(Self.conversation) FROM session_v2
        WHERE id IN (SELECT value FROM json_each(?))
        """, .json(ids), read: conversation)
      return Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The conversations at the top in which something was written since a moment, as far as anybody
    /// can tell. A time that is too early to be real does not say that nothing was.
    func conversations(changedSince date: Date) throws -> [Conversation] {
      try database.rows(
        """
        SELECT \(Self.conversation) FROM session_v2
        WHERE parent_id IS NULL AND (time_updated >= ? OR time_updated <= \(Self.earliest))
        """, .integer(Int64(date.timeIntervalSince1970 * 1000)), read: conversation)
    }

    /// The conversation at the top that was written last in exactly this folder. A window that is
    /// told to go on without saying with which one opens it, unless somebody has put it away.
    func last(in directory: String) throws -> String? {
      if let known = found.last[directory] { return known }
      let last = try database.rows(
        """
        SELECT id FROM session_v2 WHERE parent_id IS NULL AND directory = ?
          \(connection.hasArchive ? "AND time_archived IS NULL" : "")
        ORDER BY time_updated DESC LIMIT 1
        """, .text(directory)
      ) { $0.text(0) }.first
      found.last[directory] = .some(last)
      return last
    }

    private static let conversation = "id, directory, title, time_updated, time_busy, time_idle"

    private func conversation(_ row: Database.Row) -> Conversation {
      let title = row.optionalText(2)
      return Conversation(
        id: row.text(0), directory: row.text(1), title: title?.isEmpty == true ? nil : title,
        changedAt: [3, 4, 5].compactMap { Date(milliseconds: row.double($0)) }.max())
    }

    /// The conversation at the top of each of these. One that is not there, or is below one that
    /// is not, is left out.
    func tops(of ids: Set<String>) throws -> [String: String] {
      let new = ids.filter { found.tops[$0] == nil && knownTops[$0] == nil }
      if !new.isEmpty {
        try database.rows(
          """
          WITH RECURSIVE up(id, above) AS (
            SELECT value, value FROM json_each(?)
            UNION
            SELECT up.id, s.parent_id FROM up JOIN session_v2 s ON s.id = up.above
            WHERE s.parent_id IS NOT NULL)
          SELECT up.id, up.above FROM up JOIN session_v2 s ON s.id = up.above
          WHERE s.parent_id IS NULL
          """, .json(new)
        ) { found.tops[$0.text(0)] = $0.text(1) }
      }
      return ids.reduce(into: [:]) { tops, id in
        guard let top = found.tops[id] ?? knownTops[id] else { return }
        tops[id] = top
        found.tops[id] = top
      }
    }

    /// The activity of a conversation and of everything below it. That can be hundreds of agents,
    /// so it is found out once for each conversation.
    func activity(of id: String) throws -> Activity {
      if let known = found.activities[id] { return known }
      if let known = unchanged?.activities[id] {
        found.activities[id] = known
        return known
      }
      func ask(_ question: String) throws -> (activity: Activity, invalidTime: Bool)? {
        try database.rows(question, .text(id)) { row in
          let times = (0..<3).map { Date(milliseconds: row.double($0)) }
          let sign = row.integer(3)
          let activity = Activity(
            lastBegunAt: times[0], lastWorkedAt: times[..<2].compactMap(\.self).max(),
            lastWrittenAt: sign == 2 ? nil : times[2])
          return (activity: activity, invalidTime: sign == 2)
        }.first
      }
      // Stop checking depth at the first grandchild. Aggregating the whole first level only
      // to discard it is expensive for a conversation with hundreds of agents.
      let nested =
        try database.rows(
          """
          SELECT 1 FROM session_v2 agent WHERE parent_id = ?1
            AND EXISTS (SELECT 1 FROM session_v2 WHERE parent_id = agent.id)
          LIMIT 1
          """, .text(id)
        ) { _ in true }.first == true
      var answer = try ask(nested ? Self.activityWithAllBelow : Self.activityWithAgents)
      // On malformed data the top may be missing. Follow the family from the top as before.
      if !nested, answer?.invalidTime == true { answer = try ask(Self.activityWithAllBelow) }
      let activity =
        answer?.activity ?? Activity(lastBegunAt: nil, lastWorkedAt: nil, lastWrittenAt: nil)
      found.activities[id] = activity
      return activity
    }

    private static let earliest = Int64(Date.earliestMilliseconds)

    /// The last column is 2 when something was written too early to be real, or at no time at
    /// all. The latest time does not show that. One that is too
    /// late, or no number, is the latest itself. To ask for the earliest as well takes longer.
    private static let activityWithAgents = """
      SELECT max(busy), max(idle), max(written),
        max(CASE WHEN written > \(earliest) THEN 0 ELSE 2 END) FROM (
        SELECT time_busy AS busy, time_idle AS idle, time_updated AS written
        FROM session_v2 WHERE id = ?1
        UNION ALL
        SELECT time_busy, time_idle, time_updated FROM session_v2 WHERE parent_id = ?1)
      """

    /// Each agent has one conversation above it, so none is found twice, and SQLite need not look
    /// out for that. The limit is there for a file in which two are below each other.
    private static let activityWithAllBelow = """
      WITH RECURSIVE family(id, busy, idle, written) AS (
        SELECT id, time_busy, time_idle, time_updated FROM session_v2 WHERE id = ?
        UNION ALL
        SELECT s.id, s.time_busy, s.time_idle, s.time_updated
        FROM session_v2 s JOIN family ON s.parent_id = family.id
        LIMIT 100000)
      SELECT max(busy), max(idle), max(written),
        max(CASE WHEN written > \(earliest) THEN 0 ELSE 2 END) FROM family
      """

    /// The conversations with a run that is not over, and when it began. A server that ended in
    /// the middle of one leaves it like that, so somebody has to be there who can lead it.
    func runs() throws -> [String: Date] {
      let runs = try database.rows(
        """
        SELECT id, time_busy, time_suspended FROM session_v2 WHERE time_suspended IS NOT NULL
        """
      ) { row in
        // The second time is when the run was taken on. For a moment the first one still says
        // when the run before it began. When neither can be told, any server may lead it.
        let times = [1, 2].compactMap { Date(milliseconds: row.double($0)) }
        return (row.text(0), times.max() ?? .distantFuture)
      }
      return Dictionary(runs, uniquingKeysWith: max)
    }

    /// Whether the conversation has asked the person something and waits for the answer. The last
    /// message can hold all that its tools have read, so it is gone through once.
    func isAsking(_ id: String) throws -> Bool {
      if let known = found.questions[id] { return known }
      if let known = unchanged?.questions[id] {
        found.questions[id] = known
        return known
      }
      let isAsking =
        try database.rows(
          """
          SELECT 1 FROM session_part
          WHERE session_id = ?1 AND type = 'tool' AND message_id = (
              SELECT id FROM session_message WHERE session_id = ?1 AND type = 'assistant'
              ORDER BY seq DESC LIMIT 1)
            AND CASE WHEN json_valid(data) THEN json_extract(data, '$.name') = 'question'
              AND json_extract(data, '$.state.status') = 'running' END
          LIMIT 1
          """, .text(id)
        ) { _ in true }.first ?? false
      found.questions[id] = isAsking
      return isAsking
    }

    /// The sessions of Claude Code each of these conversations goes on in now, one for each folder
    /// that was given to Claude Code for it. They change, and nothing in the database tells what
    /// they were before.
    func claudeSessions(of ids: Set<String>) throws -> [String: Set<String>] {
      guard connection.hasPlugins else { return [:] }
      // A folder stands behind a colon, and the next character after that is a semicolon. Another
      // conversation that only begins alike may be in between.
      try database.rows(
        """
        SELECT id.value, kv.value FROM json_each(?2) id
          CROSS JOIN kv ON kv.key >= ?1 || id.value AND kv.key < ?1 || id.value || ';'
        WHERE substr(kv.key, length(?1 || id.value) + 1, 1) IN ('', ':')
        """, .text(claudeKeys), .json(ids.filter { found.notes[$0] == nil })
      ) { row in
        let id = row.text(0)
        let known = knownNotes[id]?.first { row.holds($0.text, in: 1) }
        found.notes[id, default: []].append(
          try known ?? Note(text: row.bytes(1), session: claudeSession(in: row.text(1))))
      }
      return ids.reduce(into: [:]) { sessions, id in
        let these = Set((found.notes[id] ?? []).compactMap(\.session))
        if !these.isEmpty { sessions[id] = these }
      }
    }

    /// The same for all conversations there are, which takes longer.
    func claudeSessions() throws -> [String: Set<String>] {
      guard connection.hasPlugins else { return [:] }
      var sessions: [String: Set<String>] = [:]
      try database.rows(
        """
        SELECT substr(key, length(?1) + 1, instr(substr(key, length(?1) + 1) || ':', ':') - 1),
          \(Self.claudeSession)
        FROM kv WHERE key >= ?1 AND key < ?1 || '~'
        """, .text(claudeKeys)
      ) { row in
        guard let session = row.optionalText(1) else { return }
        sessions[row.text(0), default: []].insert(session)
      }
      return sessions
    }

    private func claudeSession(in note: String) throws -> String? {
      try database.rows("SELECT \(Self.claudeSession) FROM (SELECT ? AS value)", .text(note)) {
        $0.optionalText(0)
      }.first ?? nil
    }

    /// The session of Claude Code in a note. Nobody has promised that it is in there.
    private static let claudeSession = """
      CASE WHEN json_valid(value) THEN CASE json_type(value, '$.claudeSessionID')
        WHEN 'text' THEN json_extract(value, '$.claudeSessionID') END END
      """
  }
}
