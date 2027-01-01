import Foundation
import SQLite3

/// What went wrong with a database, in SQLite's own words.
public struct StoreError: Error, CustomStringConvertible {
  public let description: String
  /// The number SQLite has for it. Nil for what the app itself has found out.
  var code: Int32?
}

/// One connection to a SQLite file.
///
/// It does one thing at a time. Whoever shares it between threads has to see to that.
final class Database {
  enum Access {
    /// The file is created when there is none.
    case full
    /// For a file that belongs to somebody else. It is never changed.
    case readOnly
  }

  enum Transaction: String {
    /// Everything read in it is from one moment, whatever others write meanwhile.
    case reading = "BEGIN"
    /// Nobody else writes until it is over.
    case writing = "BEGIN IMMEDIATE"
  }

  enum Value {
    case text(String)
    case real(Double)
    case integer(Int64)
    case null
  }

  /// A row being read. Columns are addressed by position.
  struct Row {
    fileprivate let statement: OpaquePointer

    func isNull(_ column: Int32) -> Bool {
      sqlite3_column_type(statement, column) == SQLITE_NULL
    }

    func text(_ column: Int32) -> String {
      sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
    }

    func optionalText(_ column: Int32) -> String? {
      isNull(column) ? nil : text(column)
    }

    /// The bytes of a text, for whoever wants to know later with `holds` whether it has changed.
    func bytes(_ column: Int32) -> [UInt8] {
      withBytes(of: column) { Array($0) }
    }

    /// Whether a text still is this one. For a long one that takes far less time than to read it.
    func holds(_ text: [UInt8], in column: Int32) -> Bool {
      withBytes(of: column) { found in
        text.withUnsafeBytes { known in
          guard let one = known.baseAddress, let other = found.baseAddress else {
            return known.count == found.count
          }
          return known.count == found.count && memcmp(one, other, known.count) == 0
        }
      }
    }

    private func withBytes<T>(of column: Int32, _ body: (UnsafeRawBufferPointer) -> T) -> T {
      // The bytes have to be asked for before their number.
      let start = sqlite3_column_blob(statement, column)
      return body(
        UnsafeRawBufferPointer(start: start, count: Int(sqlite3_column_bytes(statement, column))))
    }

    func double(_ column: Int32) -> Double {
      sqlite3_column_double(statement, column)
    }

    func integer(_ column: Int32) -> Int64 {
      sqlite3_column_int64(statement, column)
    }
  }

  /// How many statements are kept at most. The looks need a few dozen.
  private static let mostStatements = 100

  private let connection: OpaquePointer
  private let patience: Duration
  /// Statements that were run before, by their text. Whoever looks again and again asks the same
  /// questions each time, and to understand one takes SQLite as long as many an answer. When the
  /// tables have changed since, SQLite notices that and understands it anew by itself.
  private var statements: [String: OpaquePointer] = [:]

  /// - Parameter patience: How long to wait for somebody else who is writing.
  init(url: URL, access: Access = .full, patience: Duration = .seconds(2)) throws {
    let flags =
      switch access {
      case .full: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
      case .readOnly: SQLITE_OPEN_READONLY
      }
    var opened: OpaquePointer?
    let status = sqlite3_open_v2(url.path, &opened, flags | SQLITE_OPEN_FULLMUTEX, nil)
    guard status == SQLITE_OK, let opened else {
      let message = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open"
      sqlite3_close_v2(opened)
      throw StoreError(description: "\(url.path): \(message)", code: status)
    }
    connection = opened
    self.patience = patience
    sqlite3_busy_timeout(connection, Int32(patience / .milliseconds(1)))
    if access == .readOnly {
      // Opening alone tells nothing: the file is first looked at when something is read.
      let firstLook = "PRAGMA schema_version"
      if sqlite3_exec(connection, firstLook, nil, nil, nil) == SQLITE_CANTOPEN {
        Self.provideLog(for: url)
      }
      try execute(firstLook)
    }
  }

  deinit {
    forgetStatements()
    sqlite3_close_v2(connection)
  }

  /// Puts an empty log beside a file that has none.
  ///
  /// Whoever closes a file in WAL mode last may take its log away. SQLite cannot read such a file
  /// without one, and the SQLite in macOS does not make it for a connection that only reads. An
  /// empty log changes nothing: the owner of the file goes on with it as with its own.
  private static func provideLog(for url: URL) {
    var file = stat()
    guard stat(url.path, &file) == 0 else { return }
    // Never touches a log that is there: that one belongs to somebody who is writing.
    let log = open(
      url.path + "-wal", O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, file.st_mode & 0o777)
    if log >= 0 {
      close(log)
    }
  }

  /// Has the file keep a log of what is written, for good. From then on nobody who reads waits for
  /// whoever writes, and the other way round.
  ///
  /// SQLite waits for others before it does anything else, but gives up at once when somebody uses a
  /// file it should change to that. Two programs that make a new file at the same moment do.
  func keepLog() throws {
    let end = ContinuousClock.now + patience
    while sqlite3_exec(connection, "PRAGMA journal_mode = WAL", nil, nil, nil) != SQLITE_OK {
      guard sqlite3_errcode(connection) == SQLITE_BUSY, ContinuousClock.now < end else {
        throw failure()
      }
      Thread.sleep(forTimeInterval: 0.01)
    }
  }

  /// Runs one or more statements that take no values.
  func execute(_ sql: String) throws {
    guard sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
  }

  /// Runs a statement that gives no rows.
  func run(_ sql: String, _ values: Value...) throws {
    let statement = try statement(sql, values)
    defer { keep(statement, for: sql) }
    guard sqlite3_step(statement) == SQLITE_DONE else { throw failure() }
  }

  /// Runs a query and hands over each row it gives.
  @discardableResult
  func rows<T>(_ sql: String, _ values: Value..., read: (Row) throws -> T) throws -> [T] {
    let statement = try statement(sql, values)
    defer { keep(statement, for: sql) }
    var found: [T] = []
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_ROW: found.append(try read(Row(statement: statement)))
      case SQLITE_DONE: return found
      default: throw failure()
      }
    }
  }

  /// Runs `body` as a whole: when it fails, nothing of what it wrote is left.
  func transaction<T>(_ kind: Transaction, _ body: () throws -> T) throws -> T {
    try execute(kind.rawValue)
    do {
      let result = try body()
      try execute("COMMIT")
      return result
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  // MARK: Statements

  /// The statement with these values. Until it is kept again nobody else gets it, so the same one
  /// can be run while it is still being read.
  private func statement(_ sql: String, _ values: [Value]) throws -> OpaquePointer {
    let statement = try statements.removeValue(forKey: sql) ?? prepare(sql)
    // SQLite copies the text before the call returns.
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for (index, value) in values.enumerated() {
      let position = Int32(index + 1)
      switch value {
      case .text(let text): sqlite3_bind_text(statement, position, text, -1, transient)
      case .real(let number): sqlite3_bind_double(statement, position, number)
      case .integer(let number): sqlite3_bind_int64(statement, position, number)
      case .null: sqlite3_bind_null(statement, position)
      }
    }
    return statement
  }

  private func prepare(_ sql: String) throws -> OpaquePointer {
    var statement: OpaquePointer?
    let status = sqlite3_prepare_v3(
      connection, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &statement, nil)
    guard status == SQLITE_OK, let statement else { throw failure() }
    return statement
  }

  /// Keeps a statement for the next time. It lets go of the file and of its values, wherever
  /// somebody has stopped reading.
  private func keep(_ statement: OpaquePointer, for sql: String) {
    sqlite3_reset(statement)
    sqlite3_clear_bindings(statement)
    if statements.count >= Self.mostStatements { forgetStatements() }
    sqlite3_finalize(statements.updateValue(statement, forKey: sql))
  }

  private func forgetStatements() {
    for statement in statements.values { sqlite3_finalize(statement) }
    statements = [:]
  }

  private func failure() -> StoreError {
    StoreError(
      description: String(cString: sqlite3_errmsg(connection)), code: sqlite3_errcode(connection))
  }
}
