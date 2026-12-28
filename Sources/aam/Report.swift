import AAMCore
import AAMPlatform
import ArgumentParser
import Foundation

struct Report: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Show where CPU time went over the last days, per Session and Project.",
    discussion: """
      History is recorded while the Agent Activity Monitor app is running, and kept for 30 \
      days. What uses less than 1 % of one core is not counted.

      With --programs it is about everything on the Mac, whoever it belongs to. Small programs \
      share one row there, and what no program accounts for has another. Of what is older than a \
      few days only whole hours are known, so the totals can be about a little more than the days \
      you ask for. The last line says about which time they are.
      """
  )

  @Option(name: .long, help: "How many days back to look, from 1 to 30.")
  var days = 7

  @Flag(name: .long, help: "Show what each program used, with its memory and its disk use.")
  var programs = false

  @OptionGroup var output: OutputOptions

  func validate() throws {
    guard (1...30).contains(days) else {
      throw ValidationError("--days must be between 1 and 30.")
    }
  }

  func run() throws {
    let now = Date()
    let since = now.addingTimeInterval(-Double(days) * 86_400)
    if programs {
      let period = DateInterval(start: since, end: now)
      let report = ProgramRows(
        try read { try $0.programReport(for: period) }, days: days, since: since)
      try show(report, report.text)
    } else {
      let report = UsageRows(
        try read { try $0.usageReport(since: since) }, days: days, since: since)
      try show(report, report.text)
    }
  }

  private func read<Answer>(_ question: (Store) throws -> Answer) throws -> Answer {
    guard let answer = try? question(Store(url: Store.defaultURL)) else {
      FileHandle.standardError.write(
        Data("aam: the store at \(Store.defaultURL.path) cannot be read.\n".utf8))
      throw ExitCode(1)
    }
    return answer
  }

  private func show(_ report: some Encodable, _ text: String) throws {
    if output.json {
      try printJSON(report)
    } else {
      printText(text)
    }
  }
}

/// The shape `aam report --json` prints.
struct UsageRows: Encodable {
  struct ProjectRow: Encodable {
    let name: String
    let root: String
    let cpuSeconds: Double
  }

  struct KindRow: Encodable {
    let kind: String
    let cpuSeconds: Double
  }

  struct SessionRow: Encodable {
    let project: String
    let projectRoot: String
    /// Nil for what belongs to the Project but to no single Session.
    let session: String?
    let title: String
    let cpuSeconds: Double
    /// The most it held in one minute.
    let peakMemoryBytes: UInt64
    let peakResidentBytes: UInt64
    let byKind: [KindRow]
  }

  let since: Date
  let days: Int
  let cpuSeconds: Double
  let projects: [ProjectRow]
  let sessions: [SessionRow]

  init(_ report: UsageReport, days: Int, since: Date) {
    self.since = since
    self.days = days
    cpuSeconds = report.cpuSeconds
    projects = report.projects.map {
      ProjectRow(name: $0.project.name, root: $0.project.root, cpuSeconds: $0.cpuSeconds)
    }
    sessions = report.rows.map { row in
      SessionRow(
        project: row.project.name, projectRoot: row.project.root,
        session: row.session?.description, title: row.title, cpuSeconds: row.cpuSeconds,
        peakMemoryBytes: row.peakMemoryBytes, peakResidentBytes: row.peakResidentBytes,
        byKind: row.byKind.map { KindRow(kind: $0.kind.rawValue, cpuSeconds: $0.cpuSeconds) })
    }
  }

  var text: String {
    guard !sessions.isEmpty else { return Self.nothing(inLast: days) }
    let table = columns(
      ["CPU TIME", "PEAK MEMORY", "PROJECT", "SESSION", "MOSTLY"],
      sessions.map { row in
        [
          Format.cpuTime(row.cpuSeconds), memory(row.peakMemoryBytes), row.project, row.title,
          row.byKind.first.flatMap { ProcessKind(rawValue: $0.kind)?.label } ?? "-",
        ]
      })
    return table + "\n\n\(Format.cpuTime(cpuSeconds)) of CPU time in the last \(days) days."
  }

  static func nothing(inLast days: Int) -> String {
    "Nothing was recorded in the last \(days) days. "
      + "History is kept while the Agent Activity Monitor app is running."
  }
}
