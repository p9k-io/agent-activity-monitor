import AAMCore
import Foundation

extension Store {
  private static let stallKey = "stall_times"
  private static let growthKey = "last_growth_alert"

  private func dates(_ key: String, in database: Database) throws -> [Date] {
    guard let value = try meta(key, in: database) else { return [] }
    return try JSONDecoder().decode([Date].self, from: Data(value.utf8))
  }

  public func stalls(now: Date) throws -> [HistoryEvent] {
    try locked { database in
      let dates = try dates(Self.stallKey, in: database)
      return HistoryEvent.merged(
        dates.filter { $0 >= now - 30 * 86400 && $0 <= now }.map {
          HistoryEvent(.stall, at: $0)
        })
    }
  }

  /// Only explicit marks go to disk. Keep individual instants so a late mark can join two runs.
  public func markStall(at moment: Date, now: Date) throws {
    guard moment >= now - 30 * 86400, moment <= now else { return }
    try locked { database in
      var marks = try dates(Self.stallKey, in: database).filter { $0 >= now - 30 * 86400 }
      marks.append(moment)
      try setMeta(Self.stallKey, .json(Array(marks.suffix(256))), in: database)
    }
  }

  /// Reserve before posting so a relaunch cannot bypass the hourly limit.
  public func reserveGrowthAlert(at now: Date) throws -> Bool {
    try locked { database in
      try database.transaction(.writing) {
        if let last = try dates(Self.growthKey, in: database).last,
          now.timeIntervalSince(last) < 3600
        {
          return false
        }
        try setMeta(Self.growthKey, .json([now]), in: database)
        return true
      }
    }
  }

  func pruneIncidents(before cutoff: Date, in database: Database) throws {
    for key in [Self.stallKey, Self.growthKey] {
      let old: [Date]
      do {
        old = try dates(key, in: database)
      } catch is DecodingError {
        // A damaged optional timestamp must not roll back retention for all of History.
        try setMeta(key, nil, in: database)
        continue
      }
      let kept = old.filter { $0 >= cutoff }
      if kept.count != old.count {
        try setMeta(key, kept.isEmpty ? nil : .json(kept), in: database)
      }
    }
  }
}
