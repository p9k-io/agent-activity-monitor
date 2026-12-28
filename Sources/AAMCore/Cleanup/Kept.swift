import Foundation

/// A process a person has chosen to keep, although it may look like nobody needs it. The choice
/// holds for as long as the process runs.
public struct Kept: Sendable, Hashable, Codable {
  public let key: ProcessRecord.Key
  /// What the process was called then. The name may be stored.
  public let name: String
  public let since: Date

  public init(key: ProcessRecord.Key, name: String, since: Date) {
    self.key = key
    self.name = name
    self.since = since
  }
}
