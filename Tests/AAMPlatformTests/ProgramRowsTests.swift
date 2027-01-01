import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam report --programs` tells.
@Suite(.timeLimit(.minutes(1)))
struct ProgramRowsTests: CommandLineSuite {
  let scratch: TemporaryDirectory

  init() throws {
    scratch = try TemporaryDirectory()
    try scratch.directory("home")
  }

  static func total(
    _ program: String, cpu: Double, peak: UInt64 = 0, read: UInt64 = 0, written: UInt64 = 0
  ) -> ProgramTotal {
    ProgramTotal(
      program: program, cpuSeconds: cpu, peakMemoryBytes: peak, bytesRead: read,
      bytesWritten: written)
  }

  /// The rests used more than anything else, and are told last all the same.
  static let programs = [
    total(ProgramTotal.untraced, cpu: 9000), total("vite", cpu: 60),
    total(ProgramTotal.others, cpu: 8000, peak: 3 << 30),
    total("vitest", cpu: 7500, peak: 2 << 30, read: 5_000_000, written: 20_000_000),
  ]
  static let period = DateInterval(
    start: epoch.addingTimeInterval(-7200), end: epoch.addingTimeInterval(600))

  let rows = ProgramRows(
    ProgramReport(period: period, programs: programs), days: 7,
    since: epoch.addingTimeInterval(-3600))

  @Test func `each program has its totals, the heaviest first and the two rests last`() throws {
    let json = try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(rows).utf8))

    let programs = try #require(json["programs"]?.array)
    #expect(
      programs.map { $0["program"] }
        == ["vitest", "vite", "(other programs)", "(not traced)"].map(JSONValue.string))
    #expect(
      programs.first
        == .object([
          "program": .string("vitest"), "cpuSeconds": .integer(7500),
          "peakMemoryBytes": .integer(2 << 30), "bytesRead": .integer(5_000_000),
          "bytesWritten": .integer(20_000_000),
        ]))
    // Nobody has measured the memory of the other two.
    #expect(programs.map { $0["peakMemoryBytes"] != nil } == [true, false, true, false])
  }

  /// After a few days only whole hours are known, so it can be longer than what was asked for.
  @Test func `it says which time the totals are about, besides what was asked for`() throws {
    let json = try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(rows).utf8))

    #expect(json["days"] == .integer(7))
    #expect(json["since"] == .string("2027-01-15T07:00:00Z"))
    #expect(
      json["period"]
        == .object([
          "start": .string("2027-01-15T06:00:00Z"), "end": .string("2027-01-15T08:10:00Z"),
        ]))
    let last = try #require(rows.text.split(separator: "\n").last)
    #expect(last.hasPrefix("6h 49m of CPU time from "))
    for moment in [Self.period.start, Self.period.end] {
      #expect(last.contains(moment.formatted(date: .abbreviated, time: .shortened)))
    }
  }

  @Test func `a person reads the rests by what they are`() {
    let lines = rows.text.split(separator: "\n").map {
      $0.split(separator: /\s{2,}/).map(String.init)
    }

    #expect(lines[0] == ["CPU TIME", "PEAK MEMORY", "READ", "WRITTEN", "PROGRAM"])
    #expect(lines[1] == ["2h 5m", Format.memory(2 << 30), "5 MB", "20 MB", "vitest"])
    #expect(lines[2] == ["1m", "–", "–", "–", "vite"])
    #expect(lines[3].last == "Other programs")
    #expect(lines[4].last == "Not traced to a program")
  }

  @Test func `without any history it says when there would be one`() throws {
    let rows = ProgramRows(
      ProgramReport(period: nil, programs: []), days: 7, since: epoch)

    #expect(
      rows.text == "Nothing was recorded in the last 7 days. "
        + "History is kept while the Agent Activity Monitor app is running.")
    let json = try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(rows).utf8))
    #expect(json["programs"] == .array([]))
    #expect(json["period"] == nil)
  }

  // MARK: The built command

  @Test func `the command reads what the app has recorded`() throws {
    let minute = Date(
      timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded(.down) * 60 - 3600)
    try Store(url: store).record(
      [],
      load: [
        LoadMinute(
          machine: MachineMinute(
            start: minute, cpuPercent: 1, peakCPUPercent: 2, memoryUsed: 3, swapUsed: 0,
            pressure: .normal, bytesRead: 0, bytesWritten: 0),
          programs: [Self.total("ex\u{1B}[31mample", cpu: 90)], macStartedAt: minute)
      ])

    let report = try json("report", "--programs", "--days", "1", "--json")
    let text = String(
      decoding: try run("report", "--programs", "--days", "1").output, as: UTF8.self)

    let programs = try #require(report["programs"] as? [[String: Any]])
    #expect(programs.map { $0["cpuSeconds"] as? Double } == [90])
    #expect(report["period"] is [String: Any])
    #expect(text.contains("  example\n"))
    #expect(!text.contains("\u{1B}"))
  }

  @Test func `without the option the report is about Sessions as it always was`() throws {
    let report = try json("report", "--json")

    #expect(report.keys.sorted() == ["cpuSeconds", "days", "projects", "sessions", "since"])
  }
}
