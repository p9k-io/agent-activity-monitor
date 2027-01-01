import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMPlatform

/// Files that an earlier or a later version of the app left behind.
struct StoreMigrationTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  /// What version 0.1.1 of the app runs on every file it opens.
  static let firstSchema = """
    CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS sessions (
      harness TEXT NOT NULL, id TEXT NOT NULL, project_root TEXT NOT NULL, title TEXT,
      markers TEXT NOT NULL, last_seen_at REAL NOT NULL, ended_at REAL,
      PRIMARY KEY (harness, id));
    CREATE TABLE IF NOT EXISTS lineage (
      pid INTEGER NOT NULL, started_at REAL NOT NULL, harness TEXT NOT NULL,
      session_id TEXT NOT NULL, project_root TEXT NOT NULL,
      PRIMARY KEY (pid, started_at));
    CREATE TABLE IF NOT EXISTS requests (
      id TEXT PRIMARY KEY, created_at REAL NOT NULL, requester_harness TEXT,
      requester_id TEXT, reason TEXT NOT NULL, targets TEXT NOT NULL, status TEXT NOT NULL,
      decided_at REAL, outcome TEXT);
    CREATE TABLE IF NOT EXISTS activity (
      pid INTEGER NOT NULL, started_at REAL NOT NULL, last_busy_at REAL NOT NULL,
      PRIMARY KEY (pid, started_at));
    CREATE TABLE IF NOT EXISTS history (
      minute REAL NOT NULL, project_root TEXT NOT NULL, harness TEXT NOT NULL,
      session_id TEXT NOT NULL, kind TEXT NOT NULL, cpu_seconds REAL NOT NULL,
      peak_rss INTEGER NOT NULL,
      PRIMARY KEY (minute, project_root, harness, session_id, kind));
    PRAGMA user_version = 1;
    """

  /// Made-up rows for every table. The epoch of the fixtures is second 821,692,800 in it.
  static let firstRows = """
    INSERT INTO meta VALUES ('activity_as_of', '821692860.0');
    INSERT INTO sessions VALUES
      ('claude-code', 'running', '/work/alpha', 'Fix login', '{"ID":"running"}', 821692860, NULL),
      ('codex', 'ended', '/work/beta', NULL, '{}', 821692800, 821692830.5);
    INSERT INTO lineage VALUES
      (4242, 821692801.234567, 'claude-code', 'running', '/work/alpha'),
      (4243, 821692802, 'codex', 'ended', '/work/beta');
    INSERT INTO requests VALUES
      ('waiting', 821692800, 'claude-code', 'running', 'left over from my tests',
       '[{"pid":4242,"startedAt":821692801.234567}]', 'pending', NULL, NULL),
      ('decided', 821692810, NULL, NULL, '', '[]', 'done', 821692820,
       '{"ended":2,"endedByForce":1,"survived":0,"refused":0}');
    INSERT INTO activity VALUES
      (4242, 821692801.234567, 821692845.5), (4243, 821692802, 821692860);
    INSERT INTO history VALUES
      (821692800, '/work/alpha', 'claude-code', 'running', 'testRunner', 12.5, 500),
      (821692800, '/work/alpha', '', '', 'devServer', 0.75, 80),
      (821692860, '/work/alpha', 'claude-code', 'running', 'testRunner', 7.5, 700);
    """

  /// The columns every table has, by the name of the table.
  static let columns: [String: [String]] = [
    "meta": ["key", "value"],
    "sessions": [
      "harness", "id", "project_root", "title", "markers", "last_seen_at", "ended_at",
    ],
    "lineage": ["pid", "started_at", "harness", "session_id", "project_root"],
    "requests": [
      "id", "created_at", "requester_harness", "requester_id", "reason", "targets", "status",
      "decided_at", "outcome",
    ],
    "activity": [
      "pid", "started_at", "last_busy_at", "is_exact", "busy_since", "quiet", "cpu_seconds",
      "disk_bytes", "settled_memory", "settled_at",
    ],
    "history": [
      "minute", "project_root", "harness", "session_id", "kind", "cpu_seconds", "peak_rss",
      "peak_memory",
    ],
    "program_load": [
      "span", "start", "program", "cpu_seconds", "peak_memory", "bytes_read", "bytes_written",
    ],
    "machine_load": [
      "minute", "cpu_percent", "peak_cpu_percent", "memory_used", "swap_used", "pressure",
      "bytes_read", "bytes_written", "overload",
    ],
    "starts": ["started_at"],
    "cleanups": [
      "id", "at", "cause", "things", "programs", "outcome", "held_bytes", "used_before",
      "used_after",
    ],
    "slowdowns": ["pid", "started_at", "name", "members", "since"],
    "kept": ["pid", "started_at", "name", "since"],
    "launch_items": ["file", "label", "first_seen_at", "was_first_run"],
    "dismissed": ["id", "at"],
  ]

  /// The columns the first version had, with the ones that make a row unique first.
  static let firstColumns: [String: String] = [
    "meta": "key, value",
    "sessions": "harness, id, project_root, title, markers, last_seen_at, ended_at",
    "lineage": "pid, started_at, harness, session_id, project_root",
    "requests": """
    id, created_at, requester_harness, requester_id, reason, targets, status, decided_at, outcome
    """,
    "activity": "pid, started_at, last_busy_at",
    "history": "minute, project_root, harness, session_id, kind, cpu_seconds, peak_rss",
  ]

  /// Leaves a file of version 0.1.1 behind, with nobody connected to it.
  func makeFirst(also sql: String = "") throws {
    let database = try Database(url: url)
    try database.execute("PRAGMA journal_mode = WAL")
    try database.execute(Self.firstSchema)
    try database.execute(Self.firstRows + sql)
  }

  /// What the tables of the first version hold in the columns it had, a line for each row.
  func firstRows() throws -> [String: [String]] {
    let database = try Database(url: url, access: .readOnly)
    return try Self.firstColumns.reduce(into: [:]) { found, table in
      let values = table.value.split(separator: ",").map { "quote(\($0))" }
      found[table.key] = try database.rows(
        """
        SELECT \(values.joined(separator: " || ', ' || ")) FROM \(table.key)
        WHERE \(table.key == "meta" ? "key = 'activity_as_of'" : "true") ORDER BY 1
        """
      ) { $0.text(0) }
    }
  }

  func number(_ sql: String) throws -> Int64? {
    try Database(url: url, access: .readOnly).rows(sql) { $0.integer(0) }.first
  }

  func meta(_ key: String) throws -> String? {
    try Database(url: url, access: .readOnly)
      .rows("SELECT value FROM meta WHERE key = ?", .text(key)) { $0.text(0) }.first
  }

  // MARK: From the first version

  @Test func `a file of version 0.1.1 is brought up to date without losing a row`() throws {
    try makeFirst()
    let before = try firstRows()
    #expect(before.mapValues(\.count).values.sorted() == [1, 2, 2, 2, 2, 3])

    let store = try Store(url: url, upgrading: true)

    #expect(try number("PRAGMA user_version") == 2)
    #expect(try firstRows() == before)
    let (alpha, beta) = (Project(root: "/work/alpha"), Project(root: "/work/beta"))
    let running = SessionID(harness: .claudeCode, value: "running")
    let ended = SessionID(harness: .codex, value: "ended")
    let process = ProcessRecord.Key(pid: 4242, startedAt: epoch.addingTimeInterval(1.234567))
    let memory = try store.loadMemory()
    #expect(
      memory.sessions == [
        running: Memory.PastSession(
          project: alpha, title: "Fix login", markers: ["ID": ["running"]],
          lastSeenAt: epoch.addingTimeInterval(60), endedAt: nil),
        ended: Memory.PastSession(
          project: beta, title: nil, markers: [:], lastSeenAt: epoch,
          endedAt: epoch.addingTimeInterval(30.5)),
      ])
    #expect(
      memory.lineage == [
        process: Memory.Lineage(session: running, project: alpha),
        ProcessRecord.Key(pid: 4243, startedAt: epoch.addingTimeInterval(2)):
          Memory.Lineage(session: ended, project: beta),
      ])
    #expect(try store.requests().map(\.id) == ["waiting", "decided"])
    #expect(try store.requests(status: .pending).first?.targets == [process])
    #expect(try store.requests().last?.outcome?.endedByForce == 1)
    #expect(try store.usageTotals(since: epoch).map(\.cpuSeconds) == [0.75, 20])
  }

  static let storedMarkers: [(stored: String, markers: [String: Set<String>])] = [
    (#"{"ID":"one"}"#, ["ID": ["one"]]),
    (#"{"ID":["one","two"]}"#, ["ID": ["one", "two"]]),
    (#"{"ID":"one","MORE":["two"]}"#, ["ID": ["one"], "MORE": ["two"]]),
    (#"{"ID":7,"MORE":["two"],"NONE":[]}"#, ["MORE": ["two"]]),
    ("[]", [:]), ("not JSON", [:]),
  ]

  @Test(arguments: storedMarkers)
  func `a marker has one value in a file of version 0.1.1 and a list of them now`(
    stored: String, expected: [String: Set<String>]
  ) throws {
    try makeFirst(also: "UPDATE sessions SET markers = '\(stored)' WHERE id = 'running';")
    let store = try Store(url: url, upgrading: true)
    let running = SessionID(harness: .claudeCode, value: "running")

    var memory = try store.loadMemory()
    #expect(memory.sessions[running]?.markers == expected)

    // What has been read goes back as a list once something about the Session changes.
    memory.sessions[running]?.markers = ["ID": ["three", "one", "five", "two", "four"]]
    memory.sessions[running]?.title = "Fix logout"
    try store.save(memory)
    let written = try Database(url: url, access: .readOnly)
      .rows("SELECT markers FROM sessions WHERE id = 'running'") { $0.text(0) }
    #expect(written == [#"{"ID":["five","four","one","three","two"]}"#])
  }

  @Test func `what version 0.1.1 knew about activity is left out, because it has no totals`() throws
  {
    try makeFirst()

    let memory = try Store(url: url, upgrading: true).loadMemory()

    #expect(memory.activity.isEmpty)
    #expect(memory.activityAwake == nil)
  }

  @Test func `history of version 0.1.1 counts with what was resident, for lack of anything else`()
    throws
  {
    try makeFirst()
    let store = try Store(url: url, upgrading: true)
    let alpha = Project(root: "/work/alpha")
    let running = SessionID(harness: .claudeCode, value: "running")
    func peak(_ session: SessionID?, resident: UInt64, held: UInt64) -> UsagePeak {
      UsagePeak(project: alpha, session: session, residentBytes: resident, memoryBytes: held)
    }

    #expect(
      try store.usagePeaks(since: epoch)
        == [peak(nil, resident: 80, held: 80), peak(running, resident: 700, held: 700)])

    // The last minute of the old version goes on in the new one.
    try store.record([
      HistoryBucket(
        minute: epoch.addingTimeInterval(60), project: alpha, session: running,
        kind: .testRunner, cpuSeconds: 1, peakResidentBytes: 1000, peakMemoryBytes: 900)
    ])
    #expect(
      try store.usagePeaks(since: epoch).last == peak(running, resident: 1000, held: 900))
  }

  @Test func `a file says when it was brought up to date, and a new one says nothing`() throws {
    try makeFirst()
    let started = Date()

    _ = try Store(url: url, upgrading: true)

    let moved = try #require(try meta("migrated_at").flatMap(Double.init))
    let when = Date(timeIntervalSinceReferenceDate: moved)
    #expect(when >= started.addingTimeInterval(-1) && when <= Date().addingTimeInterval(1))
    // Opening it again changes nothing about that.
    let memory = try Store(url: url).loadMemory()
    #expect(try meta("migrated_at").flatMap(Double.init) == moved)
    #expect(memory.migratedAt == when)

    let new = scratch.url.appendingPathComponent("new.sqlite")
    #expect(try Store(url: new).loadMemory().migratedAt == nil)
    let rows = try Database(url: new, access: .readOnly).rows("SELECT key FROM meta") { $0.text(0) }
    #expect(rows == [])
  }

  @Test func `a file brought up to date has the same tables as a new one`() throws {
    try makeFirst()
    let new = scratch.url.appendingPathComponent("new.sqlite")

    _ = (try Store(url: url, upgrading: true), try Store(url: new))

    let schemas = try [url, new].map { url in
      try Database(url: url, access: .readOnly).rows(
        "SELECT name || ': ' || coalesce(sql, '') FROM sqlite_master ORDER BY name"
      ) { $0.text(0) }
    }
    #expect(schemas[0] == schemas[1])
    let columns = try Database(url: url, access: .readOnly).rows(
      """
      SELECT t.name, c.name FROM sqlite_master t, pragma_table_info(t.name) c
      WHERE t.type = 'table' ORDER BY t.name, c.cid
      """
    ) { ($0.text(0), $0.text(1)) }
    #expect(Dictionary(grouping: columns, by: \.0).mapValues { $0.map(\.1) } == Self.columns)
  }

  @Test func `a file that cannot be brought up to date stays as version 0.1.1 left it`() throws {
    // Something that is in the way of the last of the new tables.
    try makeFirst(also: "CREATE TABLE dismissed (x);")
    let before = try firstRows()

    #expect(throws: StoreError.self) { try Store(url: url, upgrading: true) }

    #expect(try number("PRAGMA user_version") == 1)
    #expect(try firstRows() == before)
    #expect(try number("SELECT count(*) FROM pragma_table_info('activity')") == 3)
    #expect(
      try number("SELECT count(*) FROM sqlite_master WHERE type = 'table'")
        == Int64(Self.firstColumns.count + 1))
    // Version 0.1.1 opens it as before.
    try Database(url: url).execute(Self.firstSchema)
    #expect(try firstRows() == before)
  }

  /// What everybody but the app is told about such a file.
  static let tooOld =
    "an older version of the app has written it. "
    + "Quit Agent Activity Monitor and open it again to bring it up to date"

  /// Its tables would get columns version 0.1.1 knows nothing about. When that version is still
  /// running, as it is after an update by Homebrew, it could not save anything from then on.
  @Test func `only the app brings a file of version 0.1.1 up to date`() throws {
    try makeFirst()
    let running = try Database(url: url)
    let before = (try Data(contentsOf: url), try firstRows())

    let refusal = #expect(throws: StoreError.self) { try Store(url: url) }

    #expect(refusal?.description == Self.tooOld)
    #expect(try Data(contentsOf: url) == before.0)
    #expect(try firstRows() == before.1)
    // It does not name the columns it writes to.
    try running.execute("INSERT INTO activity VALUES (4244, 821692803, 821692870)")
    #expect(try number("SELECT count(*) FROM activity") == 3)
  }

  /// It was a new one a moment ago, so nobody has refused it yet.
  @Test func `a file version 0.1.1 has made meanwhile is left to the app as well`() throws {
    try makeFirst()

    let refusal = #expect(throws: StoreError.self) {
      try StoreSchema.bringUpToDate(Database(url: url), upgrading: false)
    }

    #expect(refusal?.description == Self.tooOld)
    #expect(try number("PRAGMA user_version") == 1)
  }

  @Test(arguments: [true, false])
  func `the app and the command line tool may open the file at the same moment`(isOld: Bool)
    throws
  {
    if isOld { try makeFirst() }
    let before = isOld ? try firstRows() : [:]
    let url = url

    let failures = Mutex<[Bool: Set<String>]>([:])
    DispatchQueue.concurrentPerform(iterations: 8) { index in
      let isApp = index < 2
      do {
        _ = try Store(url: url, upgrading: isApp).loadMemory()
      } catch {
        failures.withLock { _ = $0[isApp, default: []].insert("\(error)") }
      }
    }

    // The command line tool may have been there first, and then an old file was still old.
    let found = failures.withLock { $0 }
    #expect(found[true] == nil)
    #expect(found[false, default: []].subtracting(isOld ? [Self.tooOld] : []) == [])
    #expect(try number("PRAGMA user_version") == 2)
    #expect(try !isOld || firstRows() == before)
  }

  /// SQLite waits by itself for whoever writes, only not before it puts a file into another mode.
  @Test func `a new file somebody else is writing to is opened as soon as they are done`() throws {
    nonisolated(unsafe) let other = try Database(url: url)
    try other.execute("BEGIN IMMEDIATE")
    let isDone = DispatchSemaphore(value: 0)
    // A thread of its own. On a busy Mac a queue may begin with this only after the store has
    // given up.
    Thread.detachNewThread {
      Thread.sleep(forTimeInterval: 0.2)
      try? other.execute("COMMIT")
      isDone.signal()
    }

    let opened = Result { try Store(url: url).loadMemory() }
    isDone.wait()

    #expect(throws: Never.self) { try opened.get() }
    #expect(try number("PRAGMA user_version") == 2)
  }

  // MARK: Other files

  @Test func `a file that was only half made is finished, and is not taken for an old one`() throws
  {
    // Version 0.1.1 made its tables one by one and wrote the version last.
    try Database(url: url).execute(
      "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)")

    let store = try Store(url: url)

    #expect(try store.loadMemory() == .empty)
    #expect(try number("PRAGMA user_version") == 2)
    #expect(try meta("migrated_at") == nil)
  }

  @Test func `a file of a newer version is left exactly as it is`() throws {
    try Database(url: url).execute(
      "CREATE TABLE meta (key TEXT, value TEXT, note TEXT); PRAGMA user_version = 3")
    let before = try Data(contentsOf: url)

    #expect(throws: StoreError.self) { try Store(url: url) }

    #expect(try Data(contentsOf: url) == before)
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: scratch.url.path) == ["aam.sqlite"])
  }

  /// It may have come out of a backup like that.
  @Test func `a file its owner may only read is brought up to date all the same`() throws {
    try makeFileOfFirstVersion()
    try setPermissions(0o400, of: "")

    let store = try Store(url: url, upgrading: true)

    #expect(try number("PRAGMA user_version") == 2)
    #expect(throws: Never.self) { try store.save(.empty) }
  }

  /// SQLite gives what it makes beside a file the permissions the file has at that moment. Whoever
  /// cannot write to the file leaves it lying there.
  @Test func `what was left beside a file that could only be read is no obstacle later`() throws {
    try makeFileOfFirstVersion()
    let beside = ["-wal", "-shm"]
    for end in beside { try? FileManager.default.removeItem(atPath: url.path + end) }
    try setPermissions(0o400, of: "")
    _ = try Database(url: url).rows("SELECT key FROM meta") { $0.text(0) }
    try setPermissions(0o600, of: "")
    try #require(beside.allSatisfy { !FileManager.default.isWritableFile(atPath: url.path + $0) })

    let store = try Store(url: url, upgrading: true)

    #expect(try number("PRAGMA user_version") == 2)
    #expect(throws: Never.self) { try store.save(.empty) }
  }

  func makeFileOfFirstVersion() throws {
    let database = try Database(url: url)
    try database.keepLog()
    try database.execute(Self.firstSchema + Self.firstRows)
  }

  func setPermissions(_ permissions: Int, of end: String) throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: permissions], ofItemAtPath: url.path + end)
  }

  @Test func `what SQLite keeps beside the file can be read by its owner only as well`() throws {
    let store = try Store(url: url)

    let files = try FileManager.default.contentsOfDirectory(atPath: scratch.url.path)
    let open = try files.filter { name in
      let file = scratch.url.appendingPathComponent(name).path
      let mode = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions]
      return try #require(mode as? NSNumber).intValue & 0o077 != 0
    }

    #expect(Set(files) == ["aam.sqlite", "aam.sqlite-shm", "aam.sqlite-wal"])
    #expect(open == [])
    withExtendedLifetime(store) {}
  }
}
