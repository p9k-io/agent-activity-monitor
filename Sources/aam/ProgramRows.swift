import AAMCore
import Foundation

/// The shape `aam report --programs --json` prints.
struct ProgramRows: Encodable {
  struct Period: Encodable {
    let start: Date
    let end: Date
  }

  struct Row: Encodable {
    /// `(other programs)` stands for all that were too small for a row of their own, and
    /// `(not traced)` for what the Mac used and nobody can tell for whom.
    let program: String
    let cpuSeconds: Double
    /// The most its processes held together at one look.
    let peakMemoryBytes: UInt64
    let bytesRead: UInt64
    let bytesWritten: UInt64
  }

  let since: Date
  let days: Int
  /// The time the totals are really about. After a few days only whole hours are known, so it can
  /// start before `since`. Left out when nothing was recorded.
  let period: Period?
  /// By CPU time, the most first, and the two rests at the end.
  let programs: [Row]
  /// The same for a person.
  let text: String

  private enum CodingKeys: CodingKey {
    case since, days, period, programs
  }

  init(_ report: ProgramReport, days: Int, since: Date) {
    let totals = report.sorted(by: .cpuTime)
    self.since = since
    self.days = days
    period = report.period.map { Period(start: $0.start, end: $0.end) }
    programs = totals.map {
      Row(
        program: $0.program, cpuSeconds: $0.cpuSeconds, peakMemoryBytes: $0.peakMemoryBytes,
        bytesRead: $0.bytesRead, bytesWritten: $0.bytesWritten)
    }
    text =
      report.period.map { Self.text(for: totals, from: $0) } ?? UsageRows.nothing(inLast: days)
  }

  private static func text(for totals: [ProgramTotal], from period: DateInterval) -> String {
    let table = columns(
      ["CPU TIME", "PEAK MEMORY", "READ", "WRITTEN", "PROGRAM"],
      totals.map { total in
        [
          Format.cpuTime(total.cpuSeconds),
          total.peakMemoryBytes > 0 ? memory(total.peakMemoryBytes) : "–",
          Format.traffic(total.bytesRead), Format.traffic(total.bytesWritten), total.label,
        ]
      })
    let moments = [period.start, period.end].map {
      $0.formatted(date: .abbreviated, time: .shortened)
    }
    return table + "\n\n\(Format.cpuTime(totals.reduce(0) { $0 + $1.cpuSeconds })) of CPU time "
      + "from \(moments[0]) to \(moments[1])."
  }
}
