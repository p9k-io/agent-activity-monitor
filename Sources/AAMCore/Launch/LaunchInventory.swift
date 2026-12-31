import Foundation

/// An on-demand view of Background items, including those without a running process.
public struct LaunchInventory: Sendable, Equatable {
  public enum Source: String, Sendable, Hashable, Codable {
    case userJobList, serviceManagement, propertyList, processTable
  }

  public enum Domain: String, Sendable, Hashable, Codable {
    case person, system
  }

  public enum State: Sendable, Equatable {
    case running(pid: Int32)
    case notRunning
    case notRegistered
    case unknown
  }

  public struct Row: Identifiable, Sendable, Equatable {
    public struct ID: Hashable, Sendable {
      let domain: Domain
      let label: String
    }
    public var id: ID { ID(domain: domain, label: label) }
    public let domain: Domain
    public let label: String
    public let sources: Set<Source>
    public let item: LaunchItem?
    public let state: State
    public let startedAt: Date?
    public let lastExit: Int32?
  }

  public let readAt: Date
  public let rows: [Row]
  /// A source can be incomplete even when it supplied some rows.
  public let unavailableSources: Set<Source>

  public func rows(matching query: String) -> [Row] {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return rows }
    return rows.filter {
      $0.label.localizedCaseInsensitiveContains(text)
        || $0.item?.file.localizedCaseInsensitiveContains(text) == true
    }
  }

  public init(
    readAt: Date, person: LaunchState.Domain?, system: LaunchState.Domain?,
    files: [LaunchItem]?, processes: [ProcessRecord]
  ) {
    self.init(
      readAt: readAt, person: person, system: system, files: files,
      keys: processes.compactMap { $0.isZombie ? nil : $0.key }, incompleteFiles: false)
  }

  package init(
    readAt: Date, person: LaunchState.Domain?, system: LaunchState.Domain?,
    files: [LaunchItem]?, keys: [ProcessRecord.Key]?, incompleteFiles: Bool
  ) {
    self.readAt = readAt
    var missing: Set<Source> = []
    if person == nil { missing.insert(.userJobList) }
    if system == nil { missing.insert(.serviceManagement) }
    if files == nil || incompleteFiles { missing.insert(.propertyList) }
    if keys == nil { missing.insert(.processTable) }
    unavailableSources = missing
    let starts = Dictionary(grouping: keys ?? [], by: \.pid)
    let shared = Set((person?.labelByPID ?? [:]).keys).intersection(
      (system?.labelByPID ?? [:]).keys)
    func entries(_ domain: Domain, _ listing: LaunchState.Domain?) -> [Row] {
      let source: Source = domain == .person ? .userJobList : .serviceManagement
      // Same precedence as LaunchdItems.state(): later folders take priority.
      var items = listing?.items ?? [:]
      for item in files ?? [] where item.isSystemWide == (domain == .system) {
        items[item.label] = item
      }
      let jobs = Dictionary(grouping: listing?.labelByPID ?? [:], by: \.value)
      let exits = listing?.lastExit ?? [:]
      let registered = (listing?.waitingLabels ?? []).union(jobs.keys).union(exits.keys)
      return registered.union(items.keys).sorted().map { label in
        let item = items[label]
        var sources: Set<Source> = item == nil ? [] : [.propertyList]
        var state: State = listing == nil ? .unknown : .notRegistered
        var start: Date?
        if registered.contains(label) {
          sources.insert(source)
          state = .notRunning
          if let matches = jobs[label] {
            if matches.count == 1, let pid = matches.first?.key, pid > 0, !shared.contains(pid) {
              state = .running(pid: pid)
              if let records = starts[pid], records.count == 1, let process = records.first,
                process.startedAt <= readAt
              {
                start = process.startedAt
                sources.insert(.processTable)
              }
            } else {
              state = .unknown
            }
          }
        }
        return Row(
          domain: domain, label: label, sources: sources, item: item, state: state,
          startedAt: start, lastExit: exits[label])
      }
    }
    rows = entries(.person, person) + entries(.system, system)
  }
}
