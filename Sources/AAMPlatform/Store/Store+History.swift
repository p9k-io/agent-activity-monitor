import AAMCore
import Foundation

extension Store {
  /// Writes what was gathered for the history, all of it in one go: writing a single row costs the
  /// disk almost as much as writing a whole minute.
  ///
  /// - Parameters:
  ///   - buckets: What Sessions used since the last time. CPU time is added to what is recorded
  ///     for the same minute, Session and kind of process, and the larger of two peaks is kept.
  ///   - minutes: What programs and the whole Mac did, each minute as a whole.
  ///   - overload: The one that lasts, for the next run of the app.
  public func record(
    _ buckets: [HistoryBucket], load minutes: [LoadMinute] = [], overload: SeenOverload? = nil
  ) throws {
    guard !buckets.isEmpty || !minutes.isEmpty else { return }
    try locked { database in
      try database.transaction(.writing) {
        for bucket in buckets { try add(bucket, in: database) }
        for minute in minutes {
          try replace(minute, in: database)
          try markOverload(foundIn: minute, in: database)
          try remember(startOfMac: minute.macStartedAt, in: database)
        }
        if let overload { try note(overload, in: database) }
      }
      // The store is writable again. A refusal here must not undo the minutes just saved.
      try? savePendingOverloads(in: database)
    }
  }

  private func add(_ bucket: HistoryBucket, in database: Database) throws {
    try database.run(
      """
      INSERT INTO history
        (minute, project_root, harness, session_id, kind, cpu_seconds, peak_rss, peak_memory)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (minute, project_root, harness, session_id, kind) DO UPDATE SET
        cpu_seconds = cpu_seconds + excluded.cpu_seconds,
        peak_rss = max(peak_rss, excluded.peak_rss),
        peak_memory = max(COALESCE(peak_memory, peak_rss), excluded.peak_memory)
      """,
      .date(bucket.minute), .text(bucket.project.root),
      .text(bucket.session?.harness.rawValue ?? ""), .text(bucket.session?.value ?? ""),
      .text(bucket.kind.rawValue), .real(bucket.cpuSeconds), .bytes(bucket.peakResidentBytes),
      .bytes(bucket.peakMemoryBytes))
  }

  /// Puts a minute in the place of what is recorded about it.
  ///
  /// A part of it may be there from before the app was started again. Then the larger part is kept
  /// as a whole. The larger value of each program would add up to more than the Mac used.
  private func replace(_ minute: LoadMinute, in database: Database) throws {
    let start = Database.Value.date(minute.start)
    let recorded = try database.rows(
      "SELECT TOTAL(cpu_seconds) FROM program_load WHERE span = 60 AND start = ?", start
    ) { $0.double(0) }
    // The same numbers added up in another order can be a tiny bit less.
    guard minute.cpuSeconds + 0.001 > recorded.reduce(0, +) else { return }

    try database.run("DELETE FROM program_load WHERE span = 60 AND start = ?", start)
    for total in minute.programs {
      try database.run(
        "INSERT INTO program_load VALUES (60, ?, ?, ?, ?, ?, ?)", start, .text(total.program),
        .real(total.cpuSeconds), .bytes(total.peakMemoryBytes), .bytes(total.bytesRead),
        .bytes(total.bytesWritten))
    }
    let machine = minute.machine
    // An app that was just started does not know yet that the Mac is overloaded.
    try database.run(
      """
      INSERT OR REPLACE INTO machine_load VALUES (
        ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8,
        COALESCE(?9, (SELECT overload FROM machine_load WHERE minute = ?1)))
      """, start, .real(machine.cpuPercent), .real(machine.peakCPUPercent),
      .bytes(machine.memoryUsed), .bytes(machine.swapUsed),
      .integer(Int64(machine.pressure.rawValue)), .bytes(machine.bytesRead),
      .bytes(machine.bytesWritten), .causes(machine.overload))
  }

  /// Marks the minutes since an overload began. When they were recorded nobody knew of it.
  private func markOverload(foundIn minute: LoadMinute, in database: Database) throws {
    guard let since = minute.overloadedSince else { return }
    try database.run(
      """
      UPDATE machine_load SET overload = ?
      WHERE overload IS NULL AND minute > ? - 60 AND minute <= ?
      """, .causes(minute.machine.overload), .date(since), .date(minute.start))
  }

  /// The system tells the start of the Mac by the clock, so it moves whenever the clock is set.
  /// What lies a few seconds beside a known start is the same one. It is followed, so that many
  /// small steps do not become another start, but not for every fraction of a second.
  private func remember(startOfMac start: Date, in database: Database) throws {
    let start = Database.Value.date(start)
    let known = try database.rows(
      "SELECT started_at FROM starts WHERE abs(started_at - ?) <= 1", start
    ) { $0.date(0) }
    guard known.isEmpty else { return }
    try database.run("DELETE FROM starts WHERE abs(started_at - ?) <= 5", start)
    try database.run("INSERT INTO starts VALUES (?)", start)
  }

  /// The CPU time used since `start`, per Session and kind of process.
  public func usageTotals(since start: Date) throws -> [UsageTotal] {
    try reading { try usageTotals(since: start, in: $0) }
  }

  func usageTotals(since start: Date, in database: Database) throws -> [UsageTotal] {
    try database.rows(
      """
      SELECT project_root, harness, session_id, kind, SUM(cpu_seconds) FROM history
      WHERE minute >= ? GROUP BY project_root, harness, session_id, kind
      ORDER BY project_root, harness, session_id, kind
      """, .date(start)
    ) { row in
      UsageTotal(
        project: Project(root: row.text(0)), session: row.session(1, 2),
        kind: ProcessKind(rawValue: row.text(3)) ?? .other, cpuSeconds: row.double(4))
    }
  }

  /// The most memory each Session held in one minute since `start`. Of history that version
  /// 0.1.1 recorded, only what was resident is known, and stands for both.
  public func usagePeaks(since start: Date) throws -> [UsagePeak] {
    try reading { try usagePeaks(since: start, in: $0) }
  }

  func usagePeaks(since start: Date, in database: Database) throws -> [UsagePeak] {
    try database.rows(
      """
      SELECT project_root, harness, session_id, MAX(resident), MAX(held) FROM (
        SELECT project_root, harness, session_id, SUM(peak_rss) AS resident,
               SUM(COALESCE(peak_memory, peak_rss)) AS held
        FROM history
        WHERE minute >= ? GROUP BY minute, project_root, harness, session_id)
      GROUP BY project_root, harness, session_id ORDER BY project_root, harness, session_id
      """, .date(start)
    ) { row in
      UsagePeak(
        project: Project(root: row.text(0)), session: row.session(1, 2),
        residentBytes: UInt64(clamping: row.integer(3)),
        memoryBytes: UInt64(clamping: row.integer(4)))
    }
  }

  /// Joins the minutes of programs from before `cutoff` into hours. Only full hours are joined, so
  /// no hour is known partly by minutes. One that is there already gets what came late.
  public func joinMinutes(before cutoff: Date) throws {
    try locked { database in
      try database.transaction(.writing) {
        let isDue = "span = 60 AND start < CAST(? / 3600 AS INTEGER) * 3600"
        try database.run(
          """
          INSERT INTO program_load
          SELECT 3600, CAST(start / 3600 AS INTEGER) * 3600.0 AS hour, program, SUM(cpu_seconds),
                 MAX(peak_memory), SUM(bytes_read), SUM(bytes_written)
          FROM program_load WHERE \(isDue) GROUP BY hour, program
          ON CONFLICT (span, start, program) DO UPDATE SET
            cpu_seconds = cpu_seconds + excluded.cpu_seconds,
            peak_memory = max(peak_memory, excluded.peak_memory),
            bytes_read = bytes_read + excluded.bytes_read,
            bytes_written = bytes_written + excluded.bytes_written
          """, .date(cutoff))
        try database.run("DELETE FROM program_load WHERE \(isDue)", .date(cutoff))
      }
    }
  }

  /// Drops history from before `cutoff`, and Cleanup requests decided before it. A request
  /// that still waits for a decision is kept however old it is. Processes go that whoever calls
  /// this does not know, so it is for the app, which knows them all.
  public func prune(before cutoff: Date) throws {
    try locked { database in
      try database.transaction(.writing) {
        try database.run("DELETE FROM history WHERE minute < ?", .date(cutoff))
        try database.run("DELETE FROM machine_load WHERE minute < ?", .date(cutoff))
        try database.run(
          "DELETE FROM program_load WHERE span IN (60, 3600) AND start < ?", .date(cutoff))
        try database.run("DELETE FROM starts WHERE started_at < ?", .date(cutoff))
        try pruneStartups(before: cutoff, in: database)
        try pruneIncidents(before: cutoff, in: database)
        try database.run(
          "DELETE FROM requests WHERE status != 'pending' AND decided_at < ?", .date(cutoff))
        try pruneProcesses(in: database)
      }
    }
  }
}

extension Database.Value {
  /// NULL when there are none.
  fileprivate static func causes(_ causes: Set<Overload.Cause>) -> Self {
    causes.isEmpty ? .null : .text(causes.map(\.rawValue).sorted().joined(separator: ","))
  }
}
