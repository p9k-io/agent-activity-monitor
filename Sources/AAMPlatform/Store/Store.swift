import AAMCore
import Foundation

/// Keeps what the app remembers in one SQLite file, shared by the app and the command line tool.
///
/// The file holds identifiers, paths and times. It never holds command lines, environment
/// values or anything a Session said.
public final class Store: @unchecked Sendable {
  /// Guards the database and pending state: one sequence of statements at a time, whoever calls.
  private let lock = NSLock()
  private let database: Database
  /// Reports are read beside everything else.
  private let reports: ReportConnection
  /// What was saved or loaded here last. Nil until then. Use it only inside `locked`.
  var known: Memory?
  /// The latest decision refused by the store. Use it only inside `locked`.
  var pendingOverloads: OverloadMemory?

  /// The version of the tables this code reads and writes.
  public static let schemaVersion = StoreSchema.version

  // MARK: Where it is

  /// The identifier of the app, which its folder has its name from.
  private static let app = "io.p9k.agent-activity-monitor"

  /// Whether this was built to try something out, as `swift build` and `scripts/run-app.sh` do.
  public static var isDebugBuild: Bool {
    #if DEBUG
      true
    #else
      false
    #endif
  }

  /// Where the store of this build lives.
  public static var defaultURL: URL { url() }

  /// Where the store of a build lives: the path in `AAM_STORE` when it is set, otherwise a folder
  /// in Application Support.
  ///
  /// A debug build has a folder of its own, so that nobody has to think of `AAM_STORE` first. A
  /// newer version may change the tables, and then the installed app saves nothing any more.
  public static func url(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    isDebugBuild: Bool = Store.isDebugBuild
  ) -> URL {
    if let path = chosenPath(in: environment) { return URL(fileURLWithPath: path) }
    return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(isDebugBuild ? app + ".debug" : app, isDirectory: true)
      .appendingPathComponent("aam.sqlite")
  }

  /// The settings that go with the store, by the name of their suite. Nil for those of the
  /// installed app.
  ///
  /// What is switched on in a build somebody tries out must not be switched on in the installed
  /// app, which looks after real work.
  public static func settingsSuite(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    isDebugBuild: Bool = Store.isDebugBuild
  ) -> String? {
    if chosenPath(in: environment) != nil { return app + ".scratch" }
    return isDebugBuild ? app + ".debug" : nil
  }

  private static func chosenPath(in environment: [String: String]) -> String? {
    environment["AAM_STORE"].flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Opens the store in a file, and makes a new one when there is none.
  ///
  /// - Parameter upgrading: Whether a file of an older version gets the tables of this one. That is
  ///   for the app alone. The version that wrote the file may still be running, as it is after
  ///   Homebrew has replaced the app, and could save nothing from then on.
  public init(url: URL, upgrading: Bool = false) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    Self.letOwnerWrite(to: url)
    database = try Database(url: url)
    reports = ReportConnection(url: url)
    try StoreSchema.check(database, upgrading: upgrading)
    // Before the first thing is written: SQLite gives the files it keeps beside this one the
    // same permissions.
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    try database.keepLog()
    // The SQLite in macOS leaves it to the system when the log gets to the disk. The minutes
    // before a Mac freezes are the ones history is there for, so they do not wait.
    try database.execute("PRAGMA synchronous = FULL")
    // Otherwise macOS says that it is there while it still has to note down that the log has grown,
    // and without that note a restart loses the end of it. This costs about a millisecond.
    try database.execute("PRAGMA fullfsync = ON")
    try StoreSchema.bringUpToDate(database, upgrading: upgrading)
  }

  /// Gives the owner of a file the right to write to it when that is missing, as it may be after a
  /// backup was restored.
  ///
  /// SQLite gives what it makes beside a file the permissions the file has at that moment, and does
  /// not change them later. Then the file cannot be written even when it has its own ones back.
  private static func letOwnerWrite(to url: URL) {
    for path in ["", "-wal", "-shm"].map({ url.path + $0 }) {
      var file = stat()
      guard stat(path, &file) == 0, file.st_mode & S_IFMT == S_IFREG, file.st_mode & S_IWUSR == 0
      else { continue }
      chmod(path, 0o600)
    }
  }

  func locked<T>(_ body: (Database) throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body(database)
  }

  /// Reads a report, all of it from one moment. Nobody who uses `locked` waits for it, and it
  /// waits for none of them.
  func reading<T>(_ body: (Database) throws -> T) throws -> T {
    try reports.reading(body)
  }

  // MARK: Single values

  func meta(_ key: String, in database: Database) throws -> String? {
    try database.rows("SELECT value FROM meta WHERE key = ?", .text(key)) { $0.text(0) }.first
  }

  /// - Parameter value: Nil takes away what was there.
  func setMeta(_ key: String, _ value: Database.Value?, in database: Database) throws {
    guard let value else {
      return try database.run("DELETE FROM meta WHERE key = ?", .text(key))
    }
    try database.run(
      """
      INSERT INTO meta (key, value) VALUES (?, ?)
      ON CONFLICT (key) DO UPDATE SET value = excluded.value
      """, .text(key), value)
  }
}

// MARK: How values are stored

extension Database.Value {
  /// A date is stored the way `Date` holds it, so that it reads back as exactly the same
  /// value. Converting to another epoch and back can change the last bit, and a process is
  /// looked up by its start time.
  static func date(_ date: Date) -> Self {
    .real(date.timeIntervalSinceReferenceDate)
  }

  /// A date in the table `meta`, where every value is text.
  static func moment(_ date: Date) -> Self {
    .text(String(date.timeIntervalSinceReferenceDate))
  }

  static func bytes(_ count: UInt64) -> Self {
    .integer(Int64(clamping: count))
  }

  static func duration(_ duration: Duration) -> Self {
    .real(seconds(in: duration))
  }

  /// A duration in the table `meta`.
  static func span(_ duration: Duration) -> Self {
    .text(String(seconds(in: duration)))
  }

  /// The number that is read back as this duration or a little less, never as more. A process
  /// that has used less CPU time than is remembered is taken for another program.
  private static func seconds(in duration: Duration) -> Double {
    var seconds = duration / .seconds(1)
    while Duration.seconds(seconds) > duration {
      seconds = seconds.nextDown
    }
    return seconds
  }

  static func json(_ value: some Encodable) -> Self {
    .text(String(decoding: (try? JSONEncoder().encode(value)) ?? Data(), as: UTF8.self))
  }

  /// NULL for what is not there.
  static func optional<T>(_ value: T?, _ stored: (T) -> Self) -> Self {
    value.map(stored) ?? .null
  }
}

extension Database.Row {
  func date(_ column: Int32) -> Date {
    Date(timeIntervalSinceReferenceDate: double(column))
  }

  func optionalDate(_ column: Int32) -> Date? {
    isNull(column) ? nil : date(column)
  }

  /// Nil when the column is empty or holds something else.
  func json<T: Decodable>(_ column: Int32, as type: T.Type) -> T? {
    optionalText(column).flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
  }

  /// The Session in two columns, or nil when they are empty: what belongs to no Session.
  func session(_ harness: Int32, _ id: Int32) -> SessionID? {
    let value = text(id)
    return value.isEmpty
      ? nil : SessionID(harness: HarnessID(rawValue: text(harness)), value: value)
  }

  func key(_ pid: Int32, _ startedAt: Int32) -> ProcessRecord.Key {
    ProcessRecord.Key(pid: Int32(truncatingIfNeeded: integer(pid)), startedAt: date(startedAt))
  }
}
