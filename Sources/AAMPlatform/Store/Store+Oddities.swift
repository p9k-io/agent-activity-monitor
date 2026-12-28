import AAMCore
import Foundation

// MARK: The first sight of background items

extension Store {
  /// When the app ran for the first time and saw what launchd runs for the person.
  private static let agentsKey = "launch_agents_since"
  /// The same for the whole Mac. launchd may not tell about that until later.
  private static let daemonsKey = "launch_daemons_since"

  /// Notes which background items there are, so that one that comes later is known to be new. Of
  /// those that are there at the first run of the app nobody knows since when.
  ///
  /// It is called whenever launchd was asked, and hardly ever has anything to write.
  func note(_ launch: LaunchState) throws {
    try locked { database in
      let known = Set(try database.rows("SELECT file FROM launch_items") { $0.text(0) })
      for (key, domain) in [(Self.agentsKey, launch.person), (Self.daemonsKey, launch.system)] {
        guard let domain else { continue }
        let isFirstRun = try meta(key, in: database) == nil
        let new = domain.added.filter { !known.contains($0.file) }
        guard isFirstRun || !new.isEmpty else { continue }
        try database.transaction(.writing) {
          if isFirstRun { try setMeta(key, .moment(launch.readAt), in: database) }
          for item in new {
            try database.run(
              """
              INSERT INTO launch_items (file, label, first_seen_at, was_first_run)
              VALUES (?, ?, ?, ?) ON CONFLICT (file) DO NOTHING
              """,
              .text(item.file), .text(item.label), .date(launch.readAt),
              .integer(isFirstRun ? 1 : 0))
          }
        }
      }
    }
  }

  /// When each background item was seen for the first time, without those that were there at the
  /// first run of the app.
  func appeared() throws -> [LaunchItem.ID: Date] {
    let items = try locked { database in
      try database.rows("SELECT file, first_seen_at FROM launch_items WHERE was_first_run = 0") {
        ($0.text(0), $0.date(1))
      }
    }
    return Dictionary(items, uniquingKeysWith: { $1 })
  }

  /// Every background item that was noted and not forgotten since.
  func notedItems() throws -> Set<LaunchItem.ID> {
    try locked { database in
      Set(try database.rows("SELECT file FROM launch_items") { $0.text(0) })
    }
  }

  /// Drops background items that are gone. When one of them comes back it is a new one.
  func forget(_ items: Set<LaunchItem.ID>) throws {
    guard !items.isEmpty else { return }
    try locked { database in
      try database.transaction(.writing) {
        for item in items {
          try database.run("DELETE FROM launch_items WHERE file = ?", .text(item))
        }
      }
    }
  }
}

// MARK: This Is Fine

extension Store {
  /// What the app has noted so far, for whoever looks only once. What cannot be read is left out.
  /// Which background items fail is not in here, because it takes two readings to tell.
  func oddityHistory() -> OddityHistory {
    OddityHistory(appeared: (try? appeared()) ?? [:], dismissed: (try? dismissed()) ?? [])
  }

  /// Keeps in mind that a person has looked at something and found it fine. It is kept for good: when
  /// the program or the background item changes, that is another oddity.
  public func dismiss(_ oddity: Oddity.ID, at date: Date) throws {
    try locked { database in
      try database.run(
        "INSERT INTO dismissed (id, at) VALUES (?, ?) ON CONFLICT (id) DO NOTHING",
        .text(oddity), .date(date))
    }
  }

  /// Everything a person has found fine. It throws when that cannot be read, so that nobody takes
  /// it for nothing.
  func dismissed() throws -> Set<Oddity.ID> {
    try locked { database in
      Set(try database.rows("SELECT id FROM dismissed") { $0.text(0) })
    }
  }
}
