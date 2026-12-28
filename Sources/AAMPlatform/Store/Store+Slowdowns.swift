import AAMCore
import Foundation

/// What is slowed down, for as long as it is.
///
/// Nobody but these records knows who is slow, so a record is there before anything is slowed
/// down, and goes after everybody has their full speed back. The app looks on one thread while a
/// person slows something down on another, so nobody writes a whole record over another one.
extension Store {
  /// Everything that is slowed down, the oldest first. It throws when that cannot be read, so that
  /// nobody takes it for nothing.
  public func slowdowns() throws -> [Slowdown] {
    try locked { try slowdowns(in: $0) }
  }

  // MARK: What a person asks for

  /// Writes down what is about to be slowed down.
  ///
  /// Whoever was in an earlier record of the same process stays in there. Whoever is in another
  /// slowdown is taken out of that one, so that its end does not speed them up.
  ///
  /// - Returns: The slowdown as it is written down now.
  @discardableResult
  public func save(_ slowdown: Slowdown) throws -> Slowdown {
    try locked { database in
      try database.transaction(.writing) {
        let record = slowdown.after(
          try slowdowns(in: database).first { $0.id == slowdown.id })
        try take(record.members, fromOthersThan: record.id, in: database)
        try database.run(
          """
          INSERT INTO slowdowns (pid, started_at, name, members, since) VALUES (?, ?, ?, ?, ?)
          ON CONFLICT (pid, started_at) DO UPDATE SET
            name = excluded.name, members = excluded.members, since = excluded.since
          """,
          .integer(Int64(record.root.pid)), .date(record.root.startedAt), .text(record.name),
          .json(record.members), .date(record.since))
        return record
      }
    }
  }

  /// Writes down who else is about to be slowed down with it.
  ///
  /// - Returns: The slowdown as it is written down now. Nil when it is over, and nobody would give
  ///   these their full speed back.
  public func add(
    _ processes: [ProcessRecord.Key], to slowdown: Slowdown
  ) throws -> Slowdown? {
    try locked { database in
      try database.transaction(.writing) {
        guard var record = try current(slowdown.id, since: slowdown.since, in: database) else {
          return nil
        }
        try take(processes, fromOthersThan: record.id, in: database)
        record.members = (record.members + processes).uniqued()
        try update(record, in: database)
        return record
      }
    }
  }

  /// Takes out whom the app could not slow down.
  public func remove(_ processes: [ProcessRecord.Key], from slowdown: Slowdown) throws {
    try follow([SlowdownWatch.Change(of: slowdown, left: Set(processes))])
  }

  // MARK: What a look says

  /// Writes down what a look has found out. A slowdown that has begun since the look has read the
  /// records is left alone.
  public func follow(_ changes: [SlowdownWatch.Change]) throws {
    guard !changes.isEmpty else { return }
    try locked { database in
      try database.transaction(.writing) {
        for change in changes {
          guard var record = try current(change.id, since: change.since, in: database) else {
            continue
          }
          if change.isOver {
            try database.run(
              "DELETE FROM slowdowns WHERE pid = ? AND started_at = ?",
              .integer(Int64(record.root.pid)), .date(record.root.startedAt))
          } else {
            let others = try slowdowns(in: database).filter { $0.id != record.id }
            let taken = Set(others.flatMap(\.members))
            record.members.removeAll(where: change.left.contains)
            record.members += change.joined.filter { !taken.contains($0) }
            record.members = record.members.uniqued()
            try update(record, in: database)
          }
        }
      }
    }
  }

  // MARK: The table

  private func slowdowns(in database: Database) throws -> [Slowdown] {
    try database.rows(
      "SELECT pid, started_at, name, members, since FROM slowdowns ORDER BY since, pid"
    ) { row in
      let root = row.key(0, 1)
      // Whatever runs below the root is found again.
      return Slowdown(
        root: root, name: row.text(2), members: row.json(3, as: [ProcessRecord.Key].self) ?? [root],
        since: row.date(4))
    }
  }

  /// Nil when that slowdown is over, also when the same process was slowed down again since.
  private func current(
    _ id: Slowdown.ID, since: Date, in database: Database
  ) throws -> Slowdown? {
    try slowdowns(in: database).first { $0.id == id && $0.since == since }
  }

  private func take(
    _ processes: [ProcessRecord.Key], fromOthersThan id: Slowdown.ID, in database: Database
  ) throws {
    for var other in try slowdowns(in: database)
    where other.id != id && !Set(other.members).isDisjoint(with: processes) {
      other.members.removeAll(where: processes.contains)
      try update(other, in: database)
    }
  }

  /// Changes a record that is there, and never brings one back.
  private func update(_ record: Slowdown, in database: Database) throws {
    try database.run(
      "UPDATE slowdowns SET members = ? WHERE pid = ? AND started_at = ?",
      .json(record.members), .integer(Int64(record.root.pid)), .date(record.root.startedAt))
  }
}

extension Array where Element: Hashable {
  /// Each of them once, where it was first.
  fileprivate func uniqued() -> [Element] {
    var seen: Set<Element> = []
    return filter { seen.insert($0).inserted }
  }
}
