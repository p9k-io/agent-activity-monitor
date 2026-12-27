import AAMCore
import Foundation

extension Store {
  /// Adds CPU time to what is recorded for the same minute, Session and kind of process, and
  /// keeps the larger of two peaks.
  public func record(_ buckets: [HistoryBucket]) throws {
    guard !buckets.isEmpty else { return }
    try locked { database in
      try database.transaction(.writing) {
        for bucket in buckets {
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
            .text(bucket.kind.rawValue), .real(bucket.cpuSeconds),
            .bytes(bucket.peakResidentBytes), .bytes(bucket.peakMemoryBytes))
        }
      }
    }
  }

  /// The CPU time used since `start`, per Session and kind of process.
  public func usageTotals(since start: Date) throws -> [UsageTotal] {
    try locked { database in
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
  }

  /// The most memory each Session held in one minute since `start`. Of history that version
  /// 0.1.1 recorded, only what was resident is known, and stands for both.
  public func usagePeaks(since start: Date) throws -> [UsagePeak] {
    try locked { database in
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
  }

  /// Drops history from before `cutoff`, and Cleanup requests decided before it. A request
  /// that still waits for a decision is kept however old it is. Processes go that whoever calls
  /// this does not know, so it is for the app, which knows them all.
  public func prune(before cutoff: Date) throws {
    try locked { database in
      try database.transaction(.writing) {
        try database.run("DELETE FROM history WHERE minute < ?", .date(cutoff))
        try database.run(
          "DELETE FROM requests WHERE status != 'pending' AND decided_at < ?", .date(cutoff))
        try pruneProcesses(in: database)
      }
    }
  }
}
