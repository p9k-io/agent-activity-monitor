import AAMCore
import Foundation

/// Keep only the first observed login of each of the last two boots. A second login
/// can cut the first window short, but never replaces the baseline for the next boot.
private struct RecordedStartup: Codable, Equatable {
  let boot: Date
  let login: Date
  let monitorStartedAt: Date?
  var nextLogin: Date?

  func matches(_ time: Date) -> Bool {
    // Same clock adjustment allowance as History's starts table.
    abs(boot.timeIntervalSince(time)) <= 5
  }
}

extension Store {
  private static let startupKey = "startup_logins"

  /// Call once at app launch, even when nobody opens Startup. No snapshot data is saved.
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
        try setMeta(Self.startupKey, .json(Array(starts.prefix(2))), in: database)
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
      try setMeta(Self.startupKey, kept.isEmpty ? nil : .json(kept), in: database)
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
      return StartupReport(
        current: current, previous: previous, bootKnown: true, repeatedLogin: repeated)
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
