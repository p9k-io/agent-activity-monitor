import Foundation

/// Validate the full membership against this look, without storing the process tree.
public struct GrowthMeasurements: Sendable {
  private let tree: ProcessTree
  private let ownUser: UInt32
  private let hasReadOtherUsers: Bool

  public init(tree: ProcessTree, ownUser: UInt32, hasReadOtherUsers: Bool) {
    self.tree = tree
    self.ownUser = ownUser
    self.hasReadOtherUsers = hasReadOtherUsers
  }

  fileprivate func confirms(_ group: LoadGroup) -> Bool {
    var remaining = group.memoryBytes
    for key in group.processes {
      guard let member = tree.process(key.pid), member.key == key,
        hasReadOtherUsers || member.userID == ownUser,
        !member.isZombie, member.memoryBytes > 0, member.memoryBytes <= remaining
      else { return false }
      remaining -= member.memoryBytes
    }
    return remaining == 0
  }
}

/// One run with exactly the same processes. Nothing in this report goes to the Store.
public struct GrowingGroup: Sendable, Identifiable, Equatable {
  public struct ID: Hashable, Sendable {
    let group: String
    let began: Date
  }
  public let id: ID
  public let owner: String
  public let members: Int
  public let start: Date
  public let end: Date
  public let first: UInt64
  public let latest: UInt64
  public let medians: [UInt64]
}

public struct GrowthTracker: Sendable {
  private struct Point: Sendable {
    let at: Date
    let bytes: UInt64
  }

  private struct Run: Sendable {
    let keys: [ProcessRecord.Key]
    let project: Project?
    let kind: LoadGroup.Kind
    var points: [Point] = []
    var episode: Date?
    var report: GrowingGroup?

    func matches(_ group: LoadGroup) -> Bool {
      project == group.project && kind == group.kind && keys.count == group.processes.count
        && (keys == group.processes || Set(keys) == Set(group.processes))
    }

    mutating func record(_ group: LoadGroup, at now: Date) {
      if let last = points.last, now.timeIntervalSince(last.at) < 60 { return }
      points.append(Point(at: now, bytes: group.memoryBytes))
      // Keep the baseline just before the three complete five-minute windows.
      while points.count > 1, now.timeIntervalSince(points[1].at) >= 900 { points.removeFirst() }
      guard let first = points.first, now.timeIntervalSince(first.at) >= 900 else { return }
      let base = first.bytes
      func enough(_ bytes: UInt64) -> Bool {
        bytes >= base && bytes - base >= max(256 << 20, base / 4 + (base % 4 == 0 ? 0 : 1))
      }
      // Require five minutes without confirmation before another episode can begin.
      defer {
        if let report, now.timeIntervalSince(report.end) >= 300 {
          episode = nil
          self.report = nil
        }
      }
      guard enough(group.memoryBytes) else { return }
      var medians: [UInt64] = []
      for i in [3, 2, 1] {
        let lower = now - Double(i * 300)
        let values = points.filter { $0.at > lower && $0.at <= lower + 300 }.map(\.bytes).sorted()
        guard values.count >= 2 else { return }
        let low = values[(values.count - 1) / 2]
        medians.append(low + (values[values.count / 2] - low) / 2)
      }
      guard medians[0] < medians[1], medians[1] < medians[2], enough(medians[2]) else { return }
      let began = episode ?? now
      episode = began
      report = GrowingGroup(
        id: .init(group: group.id, began: began),
        owner: [group.title, project?.name].compactMap { $0 }.joined(separator: " · "),
        members: keys.count, start: first.at, end: now, first: base, latest: group.memoryBytes,
        medians: medians)
    }
  }

  private var runs: [String: Run] = [:]
  private var previous: Date?
  public private(set) var growing: [GrowingGroup] = []
  public init() {}

  /// Check membership on every look, including those between two minute readings.
  public mutating func observe(
    _ groups: [LoadGroup], at now: Date, memory: GrowthMeasurements? = nil
  ) {
    if let previous, now < previous || now.timeIntervalSince(previous) > 120 { runs.removeAll() }
    previous = now
    var seen: Set<String> = []
    var reports: [GrowingGroup] = []
    for group in groups.prefix(4096) where group.memoryBytes > 0 && !group.processes.isEmpty {
      // Omitting it from seen discards the previous run even between two minute readings.
      guard memory?.confirms(group) != false else { continue }
      guard seen.insert(group.id).inserted else { continue }
      if runs[group.id]?.matches(group) != true {
        runs[group.id] = Run(keys: group.processes, project: group.project, kind: group.kind)
      }
      runs[group.id]?.record(group, at: now)
      if let report = runs[group.id]?.report { reports.append(report) }
    }
    if runs.count != seen.count { runs = runs.filter { seen.contains($0.key) } }
    growing = reports.sorted { $0.latest - $0.first > $1.latest - $1.first }
  }
}

public struct GrowthAlerts: Sendable {
  private var considered: Set<GrowingGroup.ID> = []
  private var last: Date?

  public init(last: Date? = nil) { self.last = last }

  /// Even while disabled, consume the episode so enabling never replays old alerts.
  public mutating func due(_ reports: [GrowingGroup], at now: Date, enabled: Bool) -> GrowingGroup?
  {
    defer { considered = Set(reports.map(\.id)) }
    guard enabled, last.map({ now.timeIntervalSince($0) >= 3600 }) ?? true,
      let report = reports.first(where: { !considered.contains($0.id) })
    else { return nil }
    last = now
    return report
  }
}
