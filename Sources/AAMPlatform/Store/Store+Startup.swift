import AAMCore
import Foundation

/// Keep only the first observed login of each of the last two boots. A second login
/// can cut the first window short, but never replaces the baseline for the next boot.
private struct RecordedStartup: Codable, Equatable {
  let boot: Date
  let login: Date
  let monitorStartedAt: Date?
  var nextLogin: Date?
  var itemsKey: String { "startup_items_\(login.timeIntervalSinceReferenceDate.bitPattern)" }

  func matches(_ time: Date) -> Bool {
    // Same clock adjustment allowance as History's starts table.
    abs(boot.timeIntervalSince(time)) <= 5
  }
}

extension Store {
  private static let startupKey = "startup_logins"

  /// Call once at app launch, even when nobody opens Startup.
  /// Pass the first snapshot time to flag a late start even if a partial minute was saved.
  public func recordStartup(_ timeline: StartupTimeline, at firstLook: Date? = nil) throws {
    guard let boot = timeline.boot?.time, let login = timeline.consoleLogin?.time else { return }
    try locked { database in
      try database.transaction(.writing) {
        var starts = try recordedStartups(in: database)
        if let index = starts.firstIndex(where: { $0.matches(boot) || $0.login == login }) {
          let first = starts[index]
          guard login > first.login, login < first.nextLogin ?? (first.login + StartupLoad.duration)
          else { return }
          starts[index].nextLogin = login
        } else {
          starts.append(RecordedStartup(boot: boot, login: login, monitorStartedAt: firstLook))
          starts.sort { $0.boot > $1.boot }
        }
        try keepStartups(Array(starts.prefix(2)), in: database)
      }
    }
  }

  /// History pruning runs on the sampler. Keep it independent of the size and format of the lists.
  private func keepStartups(_ starts: [RecordedStartup], in database: Database) throws {
    try setMeta(Self.startupKey, starts.isEmpty ? nil : .json(starts), in: database)
    try database.run(
      "DELETE FROM meta WHERE key GLOB 'startup_items_*' AND key NOT IN (?, ?)",
      .text(starts.first?.itemsKey ?? ""), .text(starts.last?.itemsKey ?? ""))
  }

  /// Collect outside the Store lock. A second writer never replaces the first observation.
  func captureStartup(_ timeline: StartupTimeline, read: () -> StartupSnapshot?) throws {
    guard let login = timeline.consoleLogin?.time, let boot = timeline.boot?.time else { return }
    func missingKey(in database: Database) throws -> String? {
      guard
        let start = try recordedStartups(in: database).first(where: {
          $0.login == login && $0.matches(boot)
        })
      else { return nil }
      let exists = try database.rows(
        "SELECT key FROM meta WHERE key = ?", .text(start.itemsKey), read: { $0.text(0) })
      return exists.isEmpty ? start.itemsKey : nil
    }
    guard try reading(missingKey) != nil,
      let snapshot = read(), snapshot.login == login, snapshot.boot == boot,
      snapshot.readAt >= login, snapshot.items.count <= 4096
    else { return }
    let encoded = Database.Value.json(snapshot)
    try locked { database in
      try database.transaction(.writing) {
        guard let key = try missingKey(in: database) else { return }
        try setMeta(key, encoded, in: database)
      }
    }
  }

  /// Claim before posting. A later callback from an older login cannot roll the claim back.
  public func claimStartupNotification(for timeline: StartupTimeline, enabled: Bool) throws -> Bool
  {
    guard enabled, let login = timeline.consoleLogin?.time else { return false }
    let key = "startup_last_notification"
    return try locked { database in
      try database.transaction(.writing) {
        if let text = try meta(key, in: database) {
          guard let last = Double(text), last < login.timeIntervalSinceReferenceDate else {
            return false
          }
        }
        try setMeta(key, .moment(login), in: database)
        return true
      }
    }
  }

  private func recordedStartups(in database: Database) throws -> [RecordedStartup] {
    guard let text = try meta(Self.startupKey, in: database),
      let starts = try? JSONDecoder().decode([RecordedStartup].self, from: Data(text.utf8)),
      starts.count <= 2
    else { return [] }
    return starts
  }

  func pruneStartups(before cutoff: Date, in database: Database) throws {
    let starts = try recordedStartups(in: database)
    let kept = starts.filter { $0.boot >= cutoff }
    if kept.count != starts.count {
      try keepStartups(kept, in: database)
    }
  }

  /// Read both windows in one History snapshot. Without a boot time the current login
  /// still has useful measurements, but there is no way to identify a different boot.
  public func startupReport(for timeline: StartupTimeline, at now: Date) throws -> StartupReport? {
    guard let login = timeline.consoleLogin?.time, login <= now else { return nil }
    return try reading { database in
      let starts = try recordedStartups(in: database)
      let recorded = starts.first { $0.login == login }
      let nextLogin = recorded?.nextLogin
      let nextBoot = starts.last { $0.boot > login }?.boot
      let current = try startupLoad(
        login: login, until: min(now, nextLogin ?? now, nextBoot ?? now),
        monitorStartedAt: recorded?.monitorStartedAt, in: database)
      guard let boot = timeline.boot?.time else {
        return StartupReport(current: current, previous: nil, bootKnown: false)
      }
      let prior = starts.first {
        !$0.matches(boot) && $0.login < boot
      }
      let previous = try prior.map {
        try startupLoad(
          login: $0.login, until: min(boot, $0.nextLogin ?? boot),
          monitorStartedAt: $0.monitorStartedAt, in: database)
      }
      let repeated = starts.contains { $0.matches(boot) && $0.login < login }
      func items(_ start: RecordedStartup?) throws -> StartupSnapshot? {
        guard let start, let text = try meta(start.itemsKey, in: database),
          let list = try? JSONDecoder().decode(StartupSnapshot.self, from: Data(text.utf8)),
          list.login == start.login, start.matches(list.boot), list.items.count <= 4096
        else { return nil }
        return list
      }
      return StartupReport(
        current: current, previous: previous, bootKnown: true, repeatedLogin: repeated,
        changes: try items(recorded)?.changes(since: items(prior)))
    }
  }

  private func startupLoad(login: Date, until: Date, monitorStartedAt: Date?, in database: Database)
    throws -> StartupLoad
  {
    let last = min(until, login + StartupLoad.duration) - 60
    let minutes = try database.rows(
      "\(Self.machineMinutes) WHERE minute BETWEEN ? AND ? ORDER BY minute",
      .date(login), .date(last), read: \.machineMinute)
    let rows = try database.rows(
      """
      SELECT start, program, cpu_seconds, peak_memory, bytes_read, bytes_written
      FROM program_load WHERE span = 60 AND start BETWEEN ? AND ?
      """, .date(login), .date(last)
    ) { row in
      (
        row.date(0),
        ProgramTotal(
          program: row.text(1), cpuSeconds: row.double(2),
          peakMemoryBytes: row.bytes(3), bytesRead: row.bytes(4), bytesWritten: row.bytes(5))
      )
    }
    return StartupLoad(
      login: login, until: until, minutes: minutes,
      programsByMinute: Dictionary(grouping: rows, by: \.0).mapValues { $0.map(\.1) },
      monitorStartedAt: monitorStartedAt)
  }
}
