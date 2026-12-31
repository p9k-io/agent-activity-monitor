import AAMCore
import Foundation

extension Store {
  /// What is remembered, all of it from one moment.
  public func loadMemory() throws -> Memory {
    try locked { database in
      let memory = try database.transaction(.reading) { try read(from: database) }
      known = memory
      return memory
    }
  }

  /// Writes what is different from what was saved or loaded here before, in one transaction.
  ///
  /// The app and the command line tool share the file, and each saves what it saw itself. So what
  /// the other one wrote meanwhile stays, and nothing is written when nothing changed.
  ///
  /// - Parameters:
  ///   - includingActivity: False for whoever only takes a look now and then. The app, which
  ///     watches all the time, knows more about activity.
  ///   - now: Tells how old a process is. A tool that runs for a moment is gone by the next save
  ///     and of no use after it, so only what has run for a minute is written.
  public func save(
    _ memory: Memory, includingActivity: Bool = true, now: Date = Date()
  ) throws {
    try locked { database in
      let changes = MemoryChanges(
        from: known ?? .empty, to: memory, includingActivity: includingActivity, now: now)
      try save(changes, in: database)
    }
  }

  /// If the first save failed, the growing processes may need a new clock. No totals from
  /// a previous boot can go with it. Sessions and lineage wait for their regular save.
  func restartActivity(
    of growing: [ProcessRecord.Key: Memory.Activity], from memory: Memory, now: Date
  ) throws {
    try locked { database in
      var before = Memory.empty
      before.activity = known?.activity ?? [:]
      before.activityAsOf = known?.activityAsOf
      before.activityAwake = known?.activityAwake
      var restart = Memory.empty
      restart.activity = growing
      restart.activityAsOf = memory.activityAsOf
      restart.activityAwake = memory.activityAwake
      let changes = MemoryChanges(from: before, to: restart, includingActivity: true, now: now)
      try save(changes, in: database)
    }
  }

  private func save(_ changes: MemoryChanges, in database: Database) throws {
    if !changes.isEmpty {
      try database.transaction(.writing) { try write(changes, to: database) }
    }
    // Only now, so that a save that failed is made up for by the next one. Taken out while it
    // is changed: a second reference would have all of it copied.
    var saved = known ?? .empty
    known = nil
    changes.apply(to: &saved)
    known = saved
  }

  /// Keep the totals from the last regular save: that is when the command line tool starts
  /// measuring activity. Only a process first seen since then needs a whole new row.
  func saveSettledMemory(of growing: [ProcessRecord.Key: Memory.Activity]) throws {
    try locked { database in
      var changes: [ProcessRecord.Key: Memory.Activity] = [:]
      for (key, activity) in growing {
        let saved = known?.activity[key]
        guard saved?.settled != activity.settled else { continue }
        var updated = saved ?? activity
        updated.settled = activity.settled
        changes[key] = updated
      }
      guard !changes.isEmpty else { return }
      try database.transaction(.writing) {
        for (key, activity) in changes { try write(activity, key, to: database) }
      }
      // A refused write is tried again at the next look that still sees growth.
      if known == nil { known = .empty }
      for (key, activity) in changes { known?.activity[key] = activity }
    }
  }

  /// Drops the processes that are only in the file because the command line tool saw them, and
  /// activity of a time when no totals were kept. Does nothing until something was saved or
  /// loaded here, for lack of anything to compare with.
  func pruneProcesses(in database: Database) throws {
    guard let known else { return }
    let keys = try database.rows("SELECT pid, started_at FROM lineage") { $0.key(0, 1) }
    for key in keys where known.lineage[key] == nil {
      try delete(key, from: "lineage", in: database)
    }
    try database.execute("DELETE FROM activity WHERE cpu_seconds IS NULL")
  }

  // MARK: Reading

  private func read(from database: Database) throws -> Memory {
    var memory = Memory.empty
    try database.rows(
      "SELECT harness, id, project_root, title, markers, last_seen_at, ended_at FROM sessions"
    ) { row in
      let id = SessionID(harness: HarnessID(rawValue: row.text(0)), value: row.text(1))
      memory.sessions[id] = Memory.PastSession(
        project: Project(root: row.text(2)), title: row.optionalText(3),
        markers: row.markers(4), lastSeenAt: row.date(5),
        endedAt: row.optionalDate(6))
    }
    try database.rows(
      "SELECT pid, started_at, harness, session_id, project_root FROM lineage"
    ) { row in
      memory.lineage[row.key(0, 1)] = Memory.Lineage(
        session: SessionID(harness: HarnessID(rawValue: row.text(2)), value: row.text(3)),
        project: Project(root: row.text(4)))
    }
    // Of a row without totals nobody can tell what its process did since.
    try database.rows(
      """
      SELECT pid, started_at, last_busy_at, is_exact, busy_since, quiet, cpu_seconds,
             disk_bytes, settled_memory, settled_at
      FROM activity WHERE cpu_seconds IS NOT NULL
      """
    ) { row in
      memory.activity[row.key(0, 1)] = Memory.Activity(
        lastBusyAt: row.date(2), isExact: row.integer(3) != 0, busySince: row.optionalDate(4),
        quiet: row.isNull(5) ? nil : row.double(5), cpu: .seconds(row.double(6)),
        disk: UInt64(clamping: row.integer(7)),
        settled: row.optionalDate(9).map {
          Memory.Settled(bytes: UInt64(clamping: row.integer(8)), at: $0)
        })
    }
    memory.activityAsOf = try number("activity_as_of", in: database)
      .map(Date.init(timeIntervalSinceReferenceDate:))
    memory.activityAwake = try number("activity_awake", in: database).map(Duration.seconds)
    memory.migratedAt = try number("migrated_at", in: database)
      .map(Date.init(timeIntervalSinceReferenceDate:))
    return memory
  }

  private func number(_ key: String, in database: Database) throws -> Double? {
    try meta(key, in: database).flatMap(Double.init)
  }

  // MARK: Writing

  private func write(_ changes: MemoryChanges, to database: Database) throws {
    for (id, session) in changes.sessions.written {
      try write(session, id, to: database)
    }
    for id in changes.sessions.removed {
      try database.run(
        "DELETE FROM sessions WHERE harness = ? AND id = ?",
        .text(id.harness.rawValue), .text(id.value))
    }
    for (key, lineage) in changes.lineage.written {
      try write(lineage, key, to: database)
    }
    for key in changes.lineage.removed {
      try delete(key, from: "lineage", in: database)
    }
    // On the first save, put processes with similar CPU totals on the same pages. Those
    // that keep working then change fewer pages together. Later saves update rows in place.
    let first = known?.activity.isEmpty ?? true
    let rows = changes.activity.written
    for (key, activity) in first ? rows.sorted(by: { $0.entry.cpu < $1.entry.cpu }) : rows {
      try write(activity, key, to: database, placingLegacyRows: first)
    }
    for key in changes.activity.removed {
      try delete(key, from: "activity", in: database)
    }
    if let judged = changes.judged {
      try setMeta("activity_as_of", judged.asOf.map(Database.Value.moment), in: database)
      try setMeta("activity_awake", judged.awake.map(Database.Value.span), in: database)
    }
  }

  // A row that is there is changed in its place. Replacing it would move it to the end of its
  // table and touch the index as well.

  private func write(
    _ session: Memory.PastSession, _ id: SessionID, to database: Database
  ) throws {
    try database.run(
      """
      INSERT INTO sessions (harness, id, project_root, title, markers, last_seen_at, ended_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (harness, id) DO UPDATE SET
        project_root = excluded.project_root, title = excluded.title,
        markers = excluded.markers, last_seen_at = excluded.last_seen_at,
        ended_at = excluded.ended_at
      """,
      .text(id.harness.rawValue), .text(id.value), .text(session.project.root),
      .optional(session.title, Database.Value.text),
      .json(session.markers.mapValues { $0.sorted() }),
      .date(session.lastSeenAt), .optional(session.endedAt, Database.Value.date))
  }

  private func write(
    _ lineage: Memory.Lineage, _ key: ProcessRecord.Key, to database: Database
  ) throws {
    try database.run(
      """
      INSERT INTO lineage (pid, started_at, harness, session_id, project_root)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT (pid, started_at) DO UPDATE SET
        harness = excluded.harness, session_id = excluded.session_id,
        project_root = excluded.project_root
      """,
      .integer(Int64(key.pid)), .date(key.startedAt), .text(lineage.session.harness.rawValue),
      .text(lineage.session.value), .text(lineage.project.root))
  }

  private func write(
    _ activity: Memory.Activity, _ key: ProcessRecord.Key, to database: Database,
    placingLegacyRows: Bool = false
  ) throws {
    // Rows from version 1 have no totals yet. Give them the same placement as a new row.
    // Even assigning rowid to itself rewrites the index, so omit it on subsequent saves.
    let placement =
      placingLegacyRows
      ? "rowid = CASE WHEN activity.cpu_seconds IS NULL THEN excluded.rowid ELSE activity.rowid END,"
      : ""
    try database.run(
      """
      INSERT INTO activity (pid, started_at, last_busy_at, is_exact, busy_since, quiet,
        cpu_seconds, disk_bytes, settled_memory, settled_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (pid, started_at) DO UPDATE SET
        \(placement)
        last_busy_at = excluded.last_busy_at, is_exact = excluded.is_exact,
        busy_since = excluded.busy_since, quiet = excluded.quiet,
        cpu_seconds = excluded.cpu_seconds, disk_bytes = excluded.disk_bytes,
        settled_memory = excluded.settled_memory, settled_at = excluded.settled_at
      """,
      .integer(Int64(key.pid)), .date(key.startedAt), .date(activity.lastBusyAt),
      .integer(activity.isExact ? 1 : 0), .optional(activity.busySince, Database.Value.date),
      .optional(activity.quiet, Database.Value.real), .duration(activity.cpu),
      .bytes(activity.disk), .optional(activity.settled) { .bytes($0.bytes) },
      .optional(activity.settled) { .date($0.at) })
  }

  private func delete(
    _ key: ProcessRecord.Key, from table: String, in database: Database
  ) throws {
    try database.run(
      "DELETE FROM \(table) WHERE pid = ? AND started_at = ?",
      .integer(Int64(key.pid)), .date(key.startedAt))
  }
}

extension Database.Row {
  /// The markers of a Session: a list of values for each variable. What is not one is left out.
  fileprivate func markers(_ column: Int32) -> [String: Set<String>] {
    (json(column, as: [String: MarkerValues].self) ?? [:])
      .mapValues(\.values).filter { !$0.value.isEmpty }
  }
}

/// The values of one marker as they are in the file. Version 0.1.1 knew a single one and wrote it
/// without a list.
private struct MarkerValues: Decodable {
  let values: Set<String>

  init(from decoder: any Decoder) throws {
    let stored = try decoder.singleValueContainer()
    if let value = try? stored.decode(String.self) {
      values = [value]
    } else {
      values = (try? stored.decode(Set<String>.self)) ?? []
    }
  }
}
