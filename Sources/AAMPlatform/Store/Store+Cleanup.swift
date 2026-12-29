import AAMCore
import Foundation

// MARK: The journal

extension Store {
  /// Writes down a Cleanup that was carried out. It can be written again when there is more to say
  /// about it, and then only the last of it is kept.
  public func add(_ record: CleanupRecord) throws {
    try locked { database in
      try database.run(
        """
        INSERT OR REPLACE INTO cleanups
          (id, at, cause, things, programs, outcome, held_bytes, used_before, used_after)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        .text(record.id), .date(record.at), .text(record.cause.rawValue),
        .integer(Int64(record.things)), .json(record.programs), .json(record.outcome),
        .bytes(record.heldBytes), .optional(record.usedBefore, Database.Value.bytes),
        .optional(record.usedAfter, Database.Value.bytes))
    }
  }

  /// The Cleanups since `start`, the latest first. One this version does not understand is left
  /// out.
  public func cleanups(since start: Date) throws -> [CleanupRecord] {
    try locked { database in
      try database.rows(
        """
        SELECT id, at, cause, things, programs, outcome, held_bytes, used_before, used_after
        FROM cleanups WHERE at >= ? ORDER BY at DESC, id
        """, .date(start)
      ) { row -> CleanupRecord? in
        guard let cause = CleanupRecord.Cause(rawValue: row.text(2)),
          let programs = row.json(4, as: [String].self),
          let outcome = row.json(5, as: CleanupRequest.Outcome.self)
        else { return nil }
        return CleanupRecord(
          id: row.text(0), at: row.date(1), cause: cause, things: Int(row.integer(3)),
          programs: programs, outcome: outcome, heldBytes: row.bytes(6) ?? 0,
          usedBefore: row.bytes(7), usedAfter: row.bytes(8))
      }
      .compactMap(\.self)
    }
  }

  /// What all the Cleanups since `start` come to.
  public func cleanupTotal(since start: Date) throws -> CleanupTotal {
    try locked { database in
      try database.rows(
        "SELECT COUNT(*), SUM(held_bytes) FROM cleanups WHERE at >= ?", .date(start)
      ) { CleanupTotal(cleanups: Int($0.integer(0)), heldBytes: $0.bytes(1) ?? 0) }.first
    } ?? CleanupTotal(cleanups: 0, heldBytes: 0)
  }
}

// MARK: What is over

extension Store {
  /// Drops what the journal says about the time before `cutoff`, and everything that has ended from
  /// what a person keeps and from what did not exit.
  ///
  /// - Parameter running: Everything that runs. When it is empty the system has not told, and
  ///   nothing is taken for ended.
  func pruneCleanup(before cutoff: Date, running: Set<ProcessRecord.Key>) throws {
    try locked { database in
      try database.run("DELETE FROM cleanups WHERE at < ?", .date(cutoff))
    }
    guard !running.isEmpty else { return }
    try removeKept { $0.filter { !running.contains($0.key) } }
    try changeLeft { $0.formIntersection(running) }
  }
}

// MARK: What did not exit

extension Store {
  private static let leftKey = "left_to_person"

  /// What has gone on although a Cleanup rule had asked it to exit, so that only a person can decide
  /// about it. Some of it may have ended since. It throws when that cannot be read, so that nobody
  /// takes it for nothing.
  func leftToPerson() throws -> Set<ProcessRecord.Key> {
    try locked { try leftToPerson(in: $0) }
  }

  /// Adds to it what did not exit this time.
  func leaveToPerson(_ processes: Set<ProcessRecord.Key>) throws {
    try changeLeft { $0.formUnion(processes) }
  }

  private func changeLeft(_ work: (inout Set<ProcessRecord.Key>) -> Void) throws {
    try locked { database in
      try database.transaction(.writing) {
        let before = try leftToPerson(in: database)
        var left = before
        work(&left)
        guard left != before else { return }
        try setMeta(Self.leftKey, left.isEmpty ? nil : .json(left), in: database)
      }
    }
  }

  private func leftToPerson(in database: Database) throws -> Set<ProcessRecord.Key> {
    try meta(Self.leftKey, in: database).flatMap {
      try? JSONDecoder().decode(Set<ProcessRecord.Key>.self, from: Data($0.utf8))
    } ?? []
  }
}

// MARK: Keep

extension Store {
  /// Everything a person has chosen to keep. Some of it may have ended since. It throws when that
  /// cannot be read, so that nobody takes it for nothing.
  public func kept() throws -> [Kept] {
    try locked { try kept(in: $0) }
  }

  /// The same without what has ended since.
  func kept(in snapshot: Snapshot) throws -> [Kept] {
    let kept = try kept()
    guard !kept.isEmpty else { return [] }
    let running = Set(snapshot.processes.map(\.key))
    return kept.filter { running.contains($0.key) }
  }

  /// Keeps some processes for as long as they run. What is kept already belongs to these from now
  /// on, so that a person gives all of it back at once.
  public func keep(_ processes: [Kept]) throws {
    try locked { database in
      try database.transaction(.writing) {
        for kept in processes {
          try database.run(
            """
            INSERT INTO kept (pid, started_at, name, since) VALUES (?, ?, ?, ?)
            ON CONFLICT (pid, started_at) DO UPDATE SET since = excluded.since
            """,
            .integer(Int64(kept.key.pid)), .date(kept.key.startedAt), .text(kept.name),
            .date(kept.since))
        }
      }
    }
  }

  /// Gives these back with whatever has joined them. A person knows it as one thing, and more may
  /// have come while they looked.
  public func stopKeeping(_ processes: Set<ProcessRecord.Key>) throws {
    try removeKept { kept in
      let moments = Set(kept.filter { processes.contains($0.key) }.map(\.since))
      return kept.filter {
        processes.contains($0.key) || $0.hasJoined && moments.contains($0.since)
      }
    }
  }

  fileprivate func removeKept(_ isOver: ([Kept]) -> [Kept]) throws {
    try locked { database in
      try database.transaction(.writing) {
        for key in isOver(try kept(in: database)).map(\.key) {
          try database.run(
            "DELETE FROM kept WHERE pid = ? AND started_at = ?",
            .integer(Int64(key.pid)), .date(key.startedAt))
        }
      }
    }
  }

  private func kept(in database: Database) throws -> [Kept] {
    try database.rows("SELECT pid, started_at, name, since FROM kept") { row in
      Kept(key: row.key(0, 1), name: row.text(2), since: row.date(3))
    }
  }
}

extension Database.Row {
  /// Nil when the column is empty.
  fileprivate func bytes(_ column: Int32) -> UInt64? {
    isNull(column) ? nil : UInt64(clamping: integer(column))
  }
}
