import AAMCore
import Foundation

extension Store {
  /// Where CPU time went since `start`, with each Session called by the title that is
  /// remembered for it.
  public func usageReport(since start: Date) throws -> UsageReport {
    UsageReport(
      totals: try usageTotals(since: start), peaks: try usagePeaks(since: start),
      titles: try sessionTitles())
  }

  /// Not taken from `loadMemory()`, which would make this the last thing loaded: the app's next
  /// save would then drop the Sessions that only the command line tool has seen.
  private func sessionTitles() throws -> [SessionID: String] {
    try locked { database in
      let titled = try database.rows(
        "SELECT harness, id, title FROM sessions WHERE title IS NOT NULL"
      ) { row in
        (SessionID(harness: HarnessID(rawValue: row.text(0)), value: row.text(1)), row.text(2))
      }
      return Dictionary(uniqueKeysWithValues: titled)
    }
  }
}
