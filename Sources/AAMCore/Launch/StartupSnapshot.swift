import Foundation

/// One observation per boot. No process identifiers, file names or arguments.
public struct StartupSnapshot: Sendable, Codable, Equatable {
  public struct Item: Sendable, Codable, Equatable {
    public let domain: LaunchInventory.Domain
    public let label: String
    /// Nil for evidence of presence alone, without a registration observation.
    public let registered: Bool?
    public let bundleID: String?
    public let version: String?
    public let receiptDate: Date?
    public let startedAt: Date?
    public let readyAt: Date?

    public init(
      domain: LaunchInventory.Domain, label: String, registered: Bool? = nil,
      bundleID: String? = nil, version: String? = nil, receiptDate: Date? = nil,
      startedAt: Date? = nil, readyAt: Date? = nil
    ) {
      self.domain = domain
      self.label = label
      self.registered = registered
      self.bundleID = bundleID
      self.version = version
      self.receiptDate = receiptDate
      self.startedAt = startedAt
      self.readyAt = readyAt
    }

    fileprivate var id: LaunchInventory.Row.ID { .init(domain: domain, label: label) }
  }

  public let boot: Date
  public let login: Date
  public let readAt: Date
  public let items: [Item]
  public let unavailableSources: Set<LaunchInventory.Source>

  public init(
    boot: Date, login: Date, readAt: Date, items: [Item],
    unavailableSources: Set<LaunchInventory.Source> = []
  ) {
    self.boot = boot
    self.login = login
    self.readAt = readAt
    self.items = items
    self.unavailableSources = unavailableSources
  }

  fileprivate func offset(_ item: Item) -> Double? {
    let origin = item.domain == .person ? login : boot
    guard let start = item.startedAt, start >= origin, start <= readAt else { return nil }
    return start.timeIntervalSince(origin)
  }

  fileprivate func duration(_ item: Item) -> Double? {
    guard let start = item.startedAt, let end = item.readyAt, start <= end, end <= readAt
    else { return nil }
    return end.timeIntervalSince(start)
  }

  public func changes(since prior: Self?) -> StartupChanges? {
    guard let prior, boot.timeIntervalSince(prior.boot) > 5,
      prior.boot <= prior.login, prior.login <= prior.readAt, prior.readAt < boot,
      boot <= login, login <= readAt
    else { return nil }
    return StartupChanges(prior: prior, current: self)
  }
}

public struct StartupChanges: Sendable, Equatable {
  public struct Version: Sendable, Equatable {
    public let domain: LaunchInventory.Domain
    public let label: String
    public let before: String
    public let after: String
  }

  public struct Timing: Sendable, Equatable {
    public let domain: LaunchInventory.Domain
    public let label: String
    public let launchOffsetDelta: Double
    public let durationDelta: Double?
  }

  public let previousRead: Date
  public let currentRead: Date
  public private(set) var comparedDomains: Set<LaunchInventory.Domain> = []
  public private(set) var added: [StartupSnapshot.Item] = []
  public private(set) var gone: [StartupSnapshot.Item] = []
  public private(set) var versions: [Version] = []
  public private(set) var installations: [StartupSnapshot.Item] = []
  public private(set) var timings: [Timing] = []

  fileprivate init(prior: StartupSnapshot, current: StartupSnapshot) {
    previousRead = prior.readAt
    currentRead = current.readAt
    let missing = prior.unavailableSources.union(current.unavailableSources)
    if !missing.contains(.userJobList) { comparedDomains.insert(.person) }
    if !missing.contains(.serviceManagement) { comparedDomains.insert(.system) }
    let old = Dictionary(grouping: prior.items, by: \.id)
    let new = Dictionary(grouping: current.items, by: \.id)
    func appeared(_ item: StartupSnapshot.Item, against others: [StartupSnapshot.Item]?) -> Bool {
      guard comparedDomains.contains(item.domain) else { return false }
      if let registered = item.registered {
        return registered && (others == nil || others?.first?.registered == false)
      }
      return others == nil && !missing.contains(.propertyList)
    }
    for item in prior.items where old[item.id]?.count == 1 && (new[item.id]?.count ?? 0) <= 1 {
      if appeared(item, against: new[item.id]) { gone.append(item) }
    }
    var installed: Set<String> = []
    for item in current.items where new[item.id]?.count == 1 && (old[item.id]?.count ?? 0) <= 1 {
      if appeared(item, against: old[item.id]) { added.append(item) }
      if let date = item.receiptDate, date > previousRead, date <= currentRead,
        installed.insert(item.bundleID ?? item.label).inserted
      {
        installations.append(item)
      }
      guard let previous = old[item.id]?.first else { continue }
      if previous.bundleID == item.bundleID, let before = previous.version,
        let after = item.version,
        !before.isEmpty, !after.isEmpty, before != after
      {
        versions.append(.init(domain: item.domain, label: item.label, before: before, after: after))
      }
      guard let start = current.offset(item), let earlier = prior.offset(previous) else { continue }
      let duration = current.duration(item).flatMap { now in
        prior.duration(previous).map { now - $0 }
      }
      if start != earlier || (duration ?? 0) != 0 {
        timings.append(
          .init(
            domain: item.domain, label: item.label, launchOffsetDelta: start - earlier,
            durationDelta: duration))
      }
    }
  }
}
