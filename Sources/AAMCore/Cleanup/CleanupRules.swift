/// What the app cleans up without asking each time, once a person has switched it on.
public enum CleanupRule: String, Sendable, Codable, CaseIterable {
  /// What Sessions have left behind when they ended.
  case leftovers
  /// Dev servers that nobody uses.
  case idleDevServers

  /// The rule that is there for a finding. Nil for everything only a person can decide about.
  init?(for finding: StaleFinding) {
    switch (finding.kind, finding.reason) {
    case (.ownerlessLeftover, .orphan): self = .leftovers
    case (.idleDevServer, _): self = .idleDevServers
    default: return nil
    }
  }
}

/// The Cleanup rules a person has switched on, and how long something must have done nothing
/// before each of them ends it.
public struct CleanupRules: Sendable, Equatable {
  /// None until a person has said so.
  public var enabled: Set<CleanupRule>
  public var leftoversAfter: Duration
  public var devServersAfter: Duration

  public init(
    enabled: Set<CleanupRule> = [], leftoversAfter: Duration = .seconds(30 * 60),
    devServersAfter: Duration = .seconds(8 * 3600)
  ) {
    self.enabled = enabled
    self.leftoversAfter = leftoversAfter
    self.devServersAfter = devServersAfter
  }
}

/// Written down in seconds, as the thresholds for Stale are. What another version did not write
/// has its default. A rule this version does not know makes all of it unreadable: what a person
/// has agreed to is not carried out by halves.
extension CleanupRules: Codable {
  private enum CodingKeys: String, CodingKey {
    case enabled, leftoversAfter, devServersAfter
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = CleanupRules()
    self.init(
      enabled: try values.decodeIfPresent(Set<CleanupRule>.self, forKey: .enabled) ?? [],
      leftoversAfter: try values.decodeIfPresent(Double.self, forKey: .leftoversAfter)
        .map { .seconds($0) } ?? defaults.leftoversAfter,
      devServersAfter: try values.decodeIfPresent(Double.self, forKey: .devServersAfter)
        .map { .seconds($0) } ?? defaults.devServersAfter)
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(enabled, forKey: .enabled)
    try values.encode(leftoversAfter.seconds, forKey: .leftoversAfter)
    try values.encode(devServersAfter.seconds, forKey: .devServersAfter)
  }
}
