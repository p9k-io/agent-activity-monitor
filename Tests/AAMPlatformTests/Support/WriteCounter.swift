import Foundation

@testable import AAMPlatform

/// Counts the rows that are written to a store from now on, whoever writes them. It asks the
/// file, through triggers of its own, and nobody who writes.
struct WriteCounter {
  private let database: Database

  init(_ url: URL) throws {
    database = try Database(url: url)
    try database.execute("CREATE TABLE written (name TEXT)")
    let tables = [
      "sessions", "lineage", "activity", "meta", "history", "program_load", "machine_load",
      "starts",
    ]
    for table in tables {
      for event in ["INSERT", "UPDATE", "DELETE"] {
        try database.execute(
          """
          CREATE TRIGGER \(table)_\(event) AFTER \(event) ON \(table)
          BEGIN INSERT INTO written VALUES ('\(table)'); END
          """)
      }
    }
  }

  /// The rows written since the last time, by the name of their table.
  func take() throws -> [String: Int] {
    let names = try database.rows("SELECT name FROM written") { $0.text(0) }
    try database.execute("DELETE FROM written")
    return Dictionary(grouping: names, by: \.self).mapValues(\.count)
  }
}
