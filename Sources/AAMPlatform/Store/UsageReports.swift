import AAMCore
import Foundation

/// The questions of the history. All of them are answered beside everything else the store does.
extension Store: HistorySource {
  /// Where CPU time went since `start`, with each Session called by the title that is
  /// remembered for it.
  public func usageReport(since start: Date) throws -> UsageReport {
    try reading { database in
      UsageReport(
        totals: try usageTotals(since: start, in: database),
        peaks: try usagePeaks(since: start, in: database),
        titles: try sessionTitles(in: database))
    }
  }

  /// What each program used in a period. A minute or an hour counts as soon as a part of it lies
  /// in the period, because nobody can tell its parts.
  public func programReport(for period: DateInterval) throws -> ProgramReport {
    let rows = try reading { database in
      // Each kind of row is found by its place in the table. Together they would take a look at
      // everything there is.
      try database.rows(
        """
        SELECT program, SUM(cpu_seconds), MAX(peak_memory), SUM(bytes_read), SUM(bytes_written),
               MIN(start), MAX(start + span)
        FROM (
          SELECT * FROM program_load WHERE span = 60 AND start > ?1 - 60 AND start < ?2
          UNION ALL
          SELECT * FROM program_load WHERE span = 3600 AND start > ?1 - 3600 AND start < ?2)
        GROUP BY program ORDER BY program
        """, .date(period.start), .date(period.end)
      ) { row in
        let total = ProgramTotal(
          program: row.text(0), cpuSeconds: row.double(1), peakMemoryBytes: row.bytes(2),
          bytesRead: row.bytes(3), bytesWritten: row.bytes(4))
        return (total: total, start: row.date(5), end: row.date(6))
      }
    }
    let ends = (rows.map(\.start).min(), rows.map(\.end).max())
    return ProgramReport(
      period: ends.0.flatMap { start in ends.1.map { DateInterval(start: start, end: $0) } },
      programs: rows.map(\.total))
  }

  /// How the load of the whole Mac went in a period.
  public func loadHistory(of period: DateInterval, mostSteps: Int = 300) throws -> LoadHistory {
    try reading { database in
      let minutes = try database.rows(
        "\(Self.machineMinutes) WHERE minute > ? - 60 AND minute < ? ORDER BY minute",
        .date(period.start), .date(period.end), read: \.machineMinute)
      let starts = try database.rows(
        "SELECT started_at FROM starts WHERE started_at BETWEEN ? AND ? ORDER BY started_at",
        .date(period.start), .date(period.end)
      ) { $0.date(0) }
      return LoadHistory(of: period, minutes: minutes, starts: starts, mostSteps: mostSteps)
    }
  }

  public func lastMinute(before moment: Date) throws -> Date? {
    try reading { database in
      try database.rows(
        "SELECT MAX(minute) FROM machine_load WHERE minute <= ? - 60", .date(moment)
      ) { $0.optionalDate(0) }.first ?? nil
    }
  }

  public func overloads(
    touching period: DateInterval
  ) throws -> [LoadHistory.OverloadedTime] {
    // How far one goes shows only when its minutes are put together. Few minutes have one, so all
    // of them are read.
    let minutes = try reading { database in
      try database.rows(
        "\(Self.machineMinutes) WHERE overload IS NOT NULL ORDER BY minute",
        read: \.machineMinute)
    }
    return LoadHistory.overloads(in: minutes, touching: period)
  }

  /// Every column that `Row.machineMinute` reads, in its order.
  private static let machineMinutes = """
    SELECT minute, cpu_percent, peak_cpu_percent, memory_used, swap_used, pressure, bytes_read,
           bytes_written, overload
    FROM machine_load
    """

  /// Not taken from `loadMemory()`, which would make this the last thing loaded: the app's next
  /// save would then drop the Sessions that only the command line tool has seen.
  private func sessionTitles(in database: Database) throws -> [SessionID: String] {
    let titled = try database.rows(
      "SELECT harness, id, title FROM sessions WHERE title IS NOT NULL"
    ) { row in
      (SessionID(harness: HarnessID(rawValue: row.text(0)), value: row.text(1)), row.text(2))
    }
    return Dictionary(uniqueKeysWithValues: titled)
  }
}

extension Database.Row {
  fileprivate func bytes(_ column: Int32) -> UInt64 { UInt64(clamping: integer(column)) }

  fileprivate var machineMinute: MachineMinute {
    MachineMinute(
      start: date(0), cpuPercent: double(1), peakCPUPercent: double(2), memoryUsed: bytes(3),
      swapUsed: bytes(4), pressure: MemoryPressure(level: Int(integer(5))), bytesRead: bytes(6),
      bytesWritten: bytes(7), overload: causes(8))
  }

  /// What caused an overload. Empty when the column is.
  fileprivate func causes(_ column: Int32) -> Set<Overload.Cause> {
    Set(text(column).split(separator: ",").compactMap { Overload.Cause(rawValue: String($0)) })
  }
}
