import Foundation
import Testing

@testable import AAMPlatform

struct DatabaseTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("theirs.db")
  }

  /// The files beside each other in the scratch directory.
  func files() throws -> Set<String> {
    Set(try FileManager.default.contentsOfDirectory(atPath: scratch.url.path))
  }

  func numbers(in database: Database) throws -> [Int64] {
    try database.rows("SELECT x FROM t ORDER BY x") { $0.integer(0) }
  }

  // MARK: Statements

  @Test func `every kind of value is read back as it was written`() throws {
    let database = try Database(url: url)
    try database.execute("CREATE TABLE t (a, b, c, d)")

    try database.run(
      "INSERT INTO t VALUES (?, ?, ?, ?)", .text("Děkuji 👋"), .real(0.1), .integer(.max), .null)

    let rows = try database.rows("SELECT a, b, c, d FROM t WHERE c = ?", .integer(.max)) { row in
      #expect(row.text(0) == "Děkuji 👋")
      #expect(row.double(1) == 0.1)
      #expect(row.integer(2) == .max)
      #expect((0..<4).map(row.isNull) == [false, false, false, true])
      #expect(row.optionalText(3) == nil)
      return row.optionalText(0)
    }
    #expect(rows == ["Děkuji 👋"])
  }

  @Test func `what SQLite refuses is one kind of error, in its own words`() throws {
    let database = try Database(url: url)
    try database.execute("CREATE TABLE t (x UNIQUE); INSERT INTO t VALUES (1)")

    func refusal(_ attempt: () throws -> Void) -> String? {
      #expect(throws: StoreError.self, performing: attempt)?.description
    }

    #expect(refusal { try database.execute("DROP TABLE u") } == "no such table: u")
    #expect(refusal { try database.rows("SELECT y FROM t") { _ in } } == "no such column: y")
    #expect(
      refusal { try database.run("INSERT INTO t VALUES (?)", .integer(1)) }
        == "UNIQUE constraint failed: t.x")
  }

  /// Whoever looks again and again asks the same questions each time, so they are understood once.
  @Test func `a question asked again gets the answer that holds by then`() throws {
    let (database, other) = (try Database(url: url), try Database(url: url))
    try other.execute("CREATE TABLE t (x); INSERT INTO t VALUES (1), (2)")
    func numbers(above least: Int64) throws -> [Int64] {
      try database.rows("SELECT x FROM t WHERE x > ? ORDER BY x", .integer(least)) { $0.integer(0) }
    }

    #expect(try numbers(above: 0) == [1, 2])
    #expect(try numbers(above: 1) == [2])
    try other.execute("INSERT INTO t VALUES (3)")
    #expect(try numbers(above: 1) == [2, 3])
    // An update of the program the file belongs to may change its tables while it is open here.
    try other.execute("ALTER TABLE t ADD COLUMN y; CREATE INDEX by_x ON t (x)")
    #expect(try numbers(above: 1) == [2, 3])
    try other.execute("DROP TABLE t")
    #expect(throws: StoreError.self) { try numbers(above: 1) }
    try other.execute("CREATE TABLE t (y, x); INSERT INTO t VALUES (8, 9)")
    #expect(try numbers(above: 1) == [9])
  }

  @Test func `a value of the time before does not stay in a statement`() throws {
    let database = try Database(url: url)
    try database.execute("CREATE TABLE t (x, y)")
    let insertion = "INSERT INTO t VALUES (?, ?)"

    try database.run(insertion, .integer(1), .text("one"))
    try database.run(insertion, .integer(2))

    #expect(
      try database.rows("SELECT y FROM t ORDER BY x") { $0.optionalText(0) } == ["one", nil])
  }

  @Test func `a question can be asked while the same one is being answered`() throws {
    let database = try Database(url: url)
    try database.execute("CREATE TABLE t (x); INSERT INTO t VALUES (1), (2)")

    let answers = try database.rows("SELECT x FROM t ORDER BY x") { row in
      [row.integer(0)] + (try numbers(in: database))
    }

    #expect(answers == [[1, 1, 2], [2, 1, 2]])
  }

  @Test func `an answer nobody hears to its end keeps nobody waiting`() throws {
    let (database, other) = (try Database(url: url), try Database(url: url, patience: .zero))
    try other.execute("CREATE TABLE t (x UNIQUE); INSERT INTO t VALUES (1), (2)")
    struct Failure: Error {}

    #expect(throws: Failure.self) { try database.rows("SELECT x FROM t") { _ in throw Failure() } }
    #expect(throws: StoreError.self) { try database.run("INSERT INTO t VALUES (?)", .integer(1)) }

    // Somebody who is still reading would have to be waited for.
    try other.execute("INSERT INTO t VALUES (3)")
    #expect(try numbers(in: database) == [1, 2, 3])
    try database.run("INSERT INTO t VALUES (?)", .integer(4))
    #expect(try numbers(in: database) == [1, 2, 3, 4])
  }

  // MARK: Transactions

  @Test func `a transaction gives what its body gives, and one that fails leaves nothing behind`()
    throws
  {
    let database = try Database(url: url)
    try database.execute("CREATE TABLE t (x UNIQUE)")

    let written = try database.transaction(.writing) {
      try database.run("INSERT INTO t VALUES (?)", .integer(1))
      return "one"
    }
    #expect(throws: StoreError.self) {
      try database.transaction(.writing) {
        try database.run("INSERT INTO t VALUES (?)", .integer(2))
        try database.run("INSERT INTO t VALUES (?)", .integer(1))
      }
    }

    #expect(written == "one")
    #expect(try numbers(in: database) == [1])
    // The next one can begin.
    try database.transaction(.writing) { try database.run("INSERT INTO t VALUES (3)") }
    #expect(try numbers(in: Database(url: url)) == [1, 3])
  }

  @Test func `everything read in one transaction is from one moment`() throws {
    let (reader, writer) = (try Database(url: url), try Database(url: url))
    try writer.execute("PRAGMA journal_mode = WAL; CREATE TABLE t (x); INSERT INTO t VALUES (1)")

    try reader.transaction(.reading) {
      #expect(try numbers(in: reader) == [1])
      try writer.execute("INSERT INTO t VALUES (2)")
      #expect(try numbers(in: reader) == [1])
    }

    #expect(try numbers(in: reader) == [1, 2])
  }

  @Test func `nobody waits for ever to change a file that somebody else goes on using`() throws {
    let other = try Database(url: url)
    try other.execute("BEGIN IMMEDIATE")
    let database = try Database(url: url, patience: .milliseconds(50))

    let start = ContinuousClock.now
    let refusal = #expect(throws: StoreError.self) { try database.keepLog() }

    #expect(refusal?.description == "database is locked")
    #expect(ContinuousClock.now - start >= .milliseconds(50))
  }

  // MARK: Reading what belongs to somebody else

  /// Makes a file in this journal mode with one number in it, and closes it.
  func makeTheirs(journal mode: String) throws {
    try Database(url: url).execute(
      "PRAGMA journal_mode = \(mode); CREATE TABLE t (x); INSERT INTO t VALUES (1)")
  }

  @Test(arguments: ["DELETE", "WAL"])
  func `a file opened to read is not changed, and nothing can be written through it`(mode: String)
    throws
  {
    try makeTheirs(journal: mode)
    let (before, listed) = (try Data(contentsOf: url), try files())

    do {
      let reader = try Database(url: url, access: .readOnly)
      #expect(try reader.transaction(.reading) { try numbers(in: reader) } == [1])
      for statement in ["INSERT INTO t VALUES (2)", "DROP TABLE t", "PRAGMA user_version = 7"] {
        #expect(throws: StoreError.self) { try reader.execute(statement) }
      }
    }

    #expect(try Data(contentsOf: url) == before)
    #expect(try files() == listed)
  }

  @Test func `a file whose log its owner took away can be read all the same`() throws {
    try makeTheirs(journal: "WAL")
    // Not every SQLite leaves the log when it closes a file, and the one in macOS does not
    // read a file without.
    for name in try files() where name != url.lastPathComponent {
      try FileManager.default.removeItem(at: scratch.url.appendingPathComponent(name))
    }
    let before = try Data(contentsOf: url)

    do {
      let reader = try Database(url: url, access: .readOnly)
      #expect(try numbers(in: reader) == [1])

      // Its owner comes back and finds everything in order.
      let owner = try Database(url: url)
      #expect(try owner.rows("PRAGMA integrity_check") { $0.text(0) } == ["ok"])
      try owner.execute("INSERT INTO t VALUES (2)")
      #expect(try numbers(in: reader) == [1, 2])
    }

    #expect(try files() == ["theirs.db", "theirs.db-shm", "theirs.db-wal"])
    #expect(try Data(contentsOf: url).prefix(100) == before.prefix(100))
  }

  @Test func `what a program that crashed left in its log is read, and stays in the log`() throws {
    let crashed = scratch.url.appendingPathComponent("crashed.db")
    let writer = try Database(url: crashed)
    try writer.execute(
      """
      PRAGMA journal_mode = WAL; CREATE TABLE t (x); INSERT INTO t VALUES (1);
      PRAGMA wal_checkpoint(TRUNCATE); INSERT INTO t VALUES (2)
      """)
    // A copy made while the file is open is what a crash leaves behind.
    for suffix in ["", "-wal"] {
      try FileManager.default.copyItem(atPath: crashed.path + suffix, toPath: url.path + suffix)
    }
    let (before, log) = (
      try Data(contentsOf: url), try Data(contentsOf: URL(fileURLWithPath: url.path + "-wal"))
    )

    do {
      let reader = try Database(url: url, access: .readOnly)
      #expect(try numbers(in: reader) == [1, 2])
    }

    #expect(try Data(contentsOf: url) == before)
    #expect(try Data(contentsOf: URL(fileURLWithPath: url.path + "-wal")) == log)
  }

  @Test func `a file that is not there is not created by who only wants to read it`() throws {
    #expect(throws: StoreError.self) { try Database(url: url, access: .readOnly) }

    #expect(try files().isEmpty)
  }

  @Test func `a file that is no database cannot be opened to read`() throws {
    try scratch.file("theirs.db", "this is not a database, just some text\n")

    #expect(throws: StoreError.self) { try Database(url: url, access: .readOnly) }

    #expect(try files() == ["theirs.db"])
  }

  @Test func `a reader waits for a busy file no longer than it was told to`() throws {
    try makeTheirs(journal: "DELETE")
    let owner = try Database(url: url)
    try owner.execute("BEGIN EXCLUSIVE")

    let started = ContinuousClock.now
    #expect(throws: StoreError.self) {
      try Database(url: url, access: .readOnly, patience: .milliseconds(50))
    }

    #expect(ContinuousClock.now - started < .seconds(1))
  }
}
