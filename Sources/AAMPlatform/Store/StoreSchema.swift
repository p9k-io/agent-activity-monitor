import Foundation

/// The tables of the store, and how a file an earlier version of the app wrote gets them.
///
/// No column holds a command line, a name taken from arguments or the value of an environment
/// variable. The one exception are the identifiers of Sessions in `sessions.markers`, by which a
/// process is known to belong to one.
enum StoreSchema {
  /// The version of the tables this code reads and writes. A change to them raises it and adds
  /// a step to `bringUpToDate`.
  static let version = 2

  /// Says of a file that it cannot be used, before anything in it is touched.
  ///
  /// Nobody can tell what the tables of a newer version mean. Those of an older one are changed only
  /// for whoever is upgrading.
  static func check(_ database: Database, upgrading: Bool) throws {
    _ = try found(in: database, upgrading: upgrading)
  }

  /// Gives a file the tables of this version, all at once or not at all.
  ///
  /// A new file takes the same steps as an old one, so both end up with the same tables.
  static func bringUpToDate(
    _ database: Database, upgrading: Bool, now: Date = Date()
  ) throws {
    guard try found(in: database, upgrading: upgrading) < version else { return }
    try database.transaction(.writing) {
      // Asked again: while this one waited for its turn, somebody else may have done it.
      let found = try found(in: database, upgrading: upgrading)
      if found < 1 {
        try database.execute(first)
      }
      if found < 2 {
        try database.execute(second)
      }
      if found == 1 {
        try database.run("INSERT INTO meta VALUES ('migrated_at', ?)", .moment(now))
      }
      try database.execute("PRAGMA user_version = \(version)")
    }
  }

  /// The version of the tables in a file: 0 in a new one.
  private static func found(in database: Database, upgrading: Bool) throws -> Int64 {
    let found = try database.rows("PRAGMA user_version") { $0.integer(0) }.first ?? 0
    guard found <= version else {
      throw StoreError(description: "a newer version of the app has written it")
    }
    guard upgrading || found == 0 || found == version else {
      throw StoreError(
        description: "an older version of the app has written it. "
          + "Quit Agent Activity Monitor and open it again to bring it up to date")
    }
    return found
  }

  /// Version 0.1.1 made these one by one, so some may be there already.
  private static let first = """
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
    """

  /// Rows of `activity` from before have no totals, and rows of `history` only the peak of what
  /// was resident.
  ///
  /// - `program_load`: `span` is 60 or 3600, the seconds a row covers.
  /// - `machine_load`: `overload` is what caused one in that minute, and NULL without one.
  /// - `starts`: when the Mac was started.
  /// - `cleanups`: `cause` is `person`, `rule:<rule>` or `request:<id>`, `things` how many
  ///   findings, Sessions or trees there were. `programs` and `outcome` are JSON.
  /// - `kept`: a row for each process of what a person asked to keep.
  /// - `dismissed`: what a person said is fine.
  private static let second = """
    ALTER TABLE activity ADD COLUMN is_exact INTEGER NOT NULL DEFAULT 1;
    ALTER TABLE activity ADD COLUMN busy_since REAL;
    ALTER TABLE activity ADD COLUMN quiet REAL;
    ALTER TABLE activity ADD COLUMN cpu_seconds REAL;
    ALTER TABLE activity ADD COLUMN disk_bytes INTEGER;
    ALTER TABLE activity ADD COLUMN settled_memory INTEGER;
    ALTER TABLE activity ADD COLUMN settled_at REAL;
    ALTER TABLE history ADD COLUMN peak_memory INTEGER;
    CREATE TABLE program_load (
      span INTEGER NOT NULL, start REAL NOT NULL, program TEXT NOT NULL,
      cpu_seconds REAL NOT NULL, peak_memory INTEGER NOT NULL,
      bytes_read INTEGER NOT NULL, bytes_written INTEGER NOT NULL,
      PRIMARY KEY (span, start, program)) WITHOUT ROWID;
    CREATE TABLE machine_load (
      minute REAL NOT NULL PRIMARY KEY,
      cpu_percent REAL NOT NULL, peak_cpu_percent REAL NOT NULL,
      memory_used INTEGER NOT NULL, swap_used INTEGER NOT NULL, pressure INTEGER NOT NULL,
      bytes_read INTEGER NOT NULL, bytes_written INTEGER NOT NULL,
      overload TEXT) WITHOUT ROWID;
    CREATE TABLE starts (started_at REAL NOT NULL PRIMARY KEY) WITHOUT ROWID;
    CREATE TABLE cleanups (
      id TEXT NOT NULL PRIMARY KEY, at REAL NOT NULL, cause TEXT NOT NULL,
      things INTEGER NOT NULL, programs TEXT NOT NULL, outcome TEXT NOT NULL,
      held_bytes INTEGER NOT NULL, used_before INTEGER, used_after INTEGER);
    CREATE TABLE slowdowns (
      pid INTEGER NOT NULL, started_at REAL NOT NULL, name TEXT NOT NULL,
      members TEXT NOT NULL, since REAL NOT NULL, PRIMARY KEY (pid, started_at));
    CREATE TABLE kept (
      pid INTEGER NOT NULL, started_at REAL NOT NULL, name TEXT NOT NULL, since REAL NOT NULL,
      PRIMARY KEY (pid, started_at));
    CREATE TABLE launch_items (
      file TEXT NOT NULL PRIMARY KEY, label TEXT NOT NULL, first_seen_at REAL NOT NULL,
      was_first_run INTEGER NOT NULL);
    CREATE TABLE dismissed (id TEXT NOT NULL PRIMARY KEY, at REAL NOT NULL);
    """
}
