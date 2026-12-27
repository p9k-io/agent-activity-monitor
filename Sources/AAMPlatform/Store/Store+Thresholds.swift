import AAMCore
import Foundation

/// What a person chose in the app, kept where the command line tool can read it.
extension Store {
  private static let thresholdsKey = "stale_thresholds"

  /// The thresholds for Stale. The defaults hold until a person chose others.
  public func staleThresholds() throws -> StaleThresholds {
    try locked { try storedThresholds(in: $0) } ?? StaleThresholds()
  }

  /// Nothing is written when they are the ones that are kept already.
  public func save(_ thresholds: StaleThresholds) throws {
    try locked { database in
      guard try storedThresholds(in: database) != thresholds else { return }
      try setMeta(Self.thresholdsKey, .json(thresholds), in: database)
    }
  }

  private func storedThresholds(in database: Database) throws -> StaleThresholds? {
    try meta(Self.thresholdsKey, in: database).flatMap {
      try? JSONDecoder().decode(StaleThresholds.self, from: Data($0.utf8))
    }
  }
}
