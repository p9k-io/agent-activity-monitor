import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// The history of programs and of the whole Mac in the file: every minute is there once and as a
/// whole, old ones are joined into hours, and in the end they go.
struct StoreLoadTests {
  let scratch: TemporaryDirectory
  let url: URL
  let store: Store

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
    store = try Store(url: url)
  }

  static let macStartedAt = epoch.addingTimeInterval(-30 * 60)

  func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  func period(_ start: Double, _ end: Double) -> DateInterval {
    DateInterval(start: at(start), end: at(end))
  }

  /// A minute so many minutes after the epoch, with the seconds of CPU time each program used in
  /// it. Each held a million times as many bytes, read ten times and wrote a hundred times as many.
  func minute(
    _ number: Double, _ programs: [String: Double], overload: Set<Overload.Cause> = [],
    since: Double? = nil, startedAt: Date = macStartedAt
  ) -> LoadMinute {
    let totals = programs.sorted { $0.key < $1.key }.map { name, cpu in
      ProgramTotal(
        program: name, cpuSeconds: cpu, peakMemoryBytes: UInt64(cpu * 1_000_000),
        bytesRead: UInt64(cpu * 10), bytesWritten: UInt64(cpu * 100))
    }
    let cpu = programs.values.reduce(0, +)
    return LoadMinute(
      machine: MachineMinute(
        start: at(number), cpuPercent: cpu, peakCPUPercent: cpu + 1, memoryUsed: UInt64(cpu * 7),
        swapUsed: UInt64(cpu * 3), pressure: .normal,
        bytesRead: totals.reduce(0) { $0 + $1.bytesRead },
        bytesWritten: totals.reduce(0) { $0 + $1.bytesWritten }, overload: overload),
      programs: totals, overloadedSince: since.map(at), macStartedAt: startedAt)
  }

  /// Everything there is about programs, whatever time it is from.
  func everything() throws -> [ProgramTotal] {
    try store.programReport(for: DateInterval(start: .distantPast, end: .distantFuture)).programs
  }

  /// How many rows cover so many seconds each.
  func rows(of span: Int64) throws -> Int {
    try store.locked { database in
      try database.rows("SELECT 1 FROM program_load WHERE span = ?", .integer(span)) { _ in }.count
    }
  }

  // MARK: One minute

  @Test func `a minute reads back as it was recorded`() throws {
    let programs = [
      ProgramTotal(
        program: "(not traced)", cpuSeconds: 2, peakMemoryBytes: 100, bytesRead: 0,
        bytesWritten: 1),
      ProgramTotal(
        program: "vite", cpuSeconds: 30.5, peakMemoryBytes: 1 << 40, bytesRead: 40,
        bytesWritten: 70),
    ]
    let mac = MachineMinute(
      start: at(3), cpuPercent: 40.6, peakCPUPercent: 90.5, memoryUsed: 7000, swapUsed: 30,
      pressure: .critical, bytesRead: 41, bytesWritten: 71, overload: [.cpu, .memory])
    let bucket = HistoryBucket(
      minute: at(3), project: Project(root: "/work/alpha"), session: nil, kind: .devServer,
      cpuSeconds: 30, peakResidentBytes: 1, peakMemoryBytes: 1)

    try store.record(
      [bucket], load: [LoadMinute(machine: mac, programs: programs, macStartedAt: at(2))])

    let other = try Store(url: url)
    #expect(
      try other.programReport(for: period(0, 60))
        == ProgramReport(period: period(3, 4), programs: programs))
    #expect(
      try other.loadHistory(of: period(0, 60))
        == LoadHistory(of: period(0, 60), minutes: [mac], starts: [at(2)]))
    #expect(try other.usageTotals(since: epoch).map(\.cpuSeconds) == [30])
  }

  @Test func `a minute that is written again replaces what was known of it`() throws {
    // While it goes on, others may come to be the heaviest in it.
    let versions = [
      minute(0, ["clang": 4, "(other programs)": 1]),
      minute(0, ["clang": 4, "vite": 9, "(other programs)": 2]),
      minute(0, ["vite": 20, "git": 10, "(other programs)": 7]),
    ]

    for version in versions {
      try store.record([], load: [version])

      #expect(try everything() == version.programs)
      #expect(
        try store.loadHistory(of: period(0, 60))
          == LoadHistory(of: period(0, 60), minutes: [version.machine], starts: []))
    }
  }

  @Test func `of a minute in which the app was started again the larger part is kept`() throws {
    let before = minute(0, ["clang": 30, "vite": 10])
    let after = minute(0, ["git": 3, "vite": 12])
    let longer = minute(0, ["git": 3, "vite": 45])

    for (written, kept) in [(before, before), (after, before), (longer, longer)] {
      try store.record([], load: [written])

      // All of it is from one of the two, or it would add up to more than the Mac used.
      #expect(try everything() == kept.programs)
      #expect(
        try store.loadHistory(of: period(0, 60)).course
          == LoadHistory(of: period(0, 60), minutes: [kept.machine], starts: []).course)
    }
  }

  @Test func `a minute in which nothing more was used is written again all the same`() throws {
    // Added up in another order, the same seconds are a tiny bit less.
    var first = minute(0, ["a": 0.1, "b": 0.2, "c": 0.3])
    try store.record([], load: [first])
    first = LoadMinute(
      machine: MachineMinute(
        start: at(0), cpuPercent: 1, peakCPUPercent: 2, memoryUsed: 4_000, swapUsed: 0,
        pressure: .critical, bytesRead: 0, bytesWritten: 0),
      programs: minute(0, ["a": 0.3, "b": 0.2999999999]).programs, macStartedAt: Self.macStartedAt)

    try store.record([], load: [first])

    #expect(try store.loadHistory(of: period(0, 60)).course.first?.first?.pressure == .critical)
  }

  @Test func `all of a minute is written or nothing`() throws {
    let bucket = HistoryBucket(
      minute: at(0), project: Project(root: "/work/alpha"), session: nil, kind: .devServer,
      cpuSeconds: 30, peakResidentBytes: 1, peakMemoryBytes: 1)
    try Database(url: url).execute(
      """
      CREATE TRIGGER refusal BEFORE INSERT ON machine_load
      BEGIN SELECT RAISE(ABORT, 'not now'); END
      """)

    #expect(throws: StoreError.self) { try store.record([bucket], load: [minute(0, ["vite": 1])]) }

    #expect(try store.usageTotals(since: .distantPast).isEmpty)
    #expect(try everything().isEmpty)
  }

  // MARK: Overloads

  @Test func `an overload is marked from its beginning, though it was found later`() throws {
    // One of them lies ahead: it is from before somebody set the clock back.
    try store.record(
      [], load: [minute(0, ["vite": 1]), minute(1, ["vite": 1]), minute(9, ["vite": 1])])
    try store.record(
      [], load: [minute(2, ["vite": 1], overload: [.memory]), minute(3, ["vite": 1])])

    try store.record(
      [], load: [minute(4, ["vite": 1]), minute(5, ["vite": 1], overload: [.cpu], since: 1.5)])

    #expect(
      try store.loadHistory(of: period(0, 60))
        == LoadHistory(
          of: period(0, 60),
          minutes: [
            minute(0, ["vite": 1]), minute(1, ["vite": 1], overload: [.cpu]),
            // What was known already stays.
            minute(2, ["vite": 1], overload: [.memory]), minute(3, ["vite": 1], overload: [.cpu]),
            minute(4, ["vite": 1], overload: [.cpu]), minute(5, ["vite": 1], overload: [.cpu]),
            minute(9, ["vite": 1]),
          ].map(\.machine), starts: []))
    #expect(try store.loadHistory(of: period(0, 60)).overloads.map(\.period) == [period(1, 6)])
  }

  @Test func `that a minute was overloaded is not forgotten after a new start of the app`() throws {
    // It takes the app a minute to find the overload again.
    try store.record([], load: [minute(0, ["vite": 5], overload: [.cpu], since: 0)])
    try store.record([], load: [minute(0, ["vite": 40])])
    // This time the first part of the minute was the larger one.
    try store.record([], load: [minute(1, ["vite": 40])])
    try store.record([], load: [minute(1, ["vite": 5], overload: [.memory], since: 1)])

    let history = try store.loadHistory(of: period(0, 60))

    #expect(history.overloads.map(\.period) == [period(0, 2)])
    #expect(history.overloads.map(\.causes) == [[.cpu, .memory]])
    #expect(try everything().map(\.cpuSeconds) == [80])
  }

  // MARK: Hours

  @Test func `joined into hours, sums and peaks stay what they were`() throws {
    // The epoch is a full hour. These are three of them, and each minute is a little different.
    let minutes = (0..<180).map { number in
      let vite = Double(number % 7) + 0.5
      let docker = Double(number % 60)
      return minute(
        Double(number),
        ["vite": vite, "Docker Desktop": docker, number < 60 ? "clang" : "git": 3])
    }
    try store.record([], load: minutes)
    let before = try everything()

    try store.joinMinutes(before: at(130))

    // Two hours are over by then, and the third one is left as it is.
    #expect(try rows(of: 3600) == 2 * 3)
    #expect(try rows(of: 60) == 60 * 3)
    let after = try everything()
    #expect(after.map(\.program) == before.map(\.program))
    #expect(after.map(\.peakMemoryBytes) == before.map(\.peakMemoryBytes))
    #expect(after.map(\.bytesRead) == before.map(\.bytesRead))
    #expect(after.map(\.bytesWritten) == before.map(\.bytesWritten))
    #expect(zip(after, before).allSatisfy { abs($0.cpuSeconds - $1.cpuSeconds) < 0.000_001 })
    // In the first hour Docker Desktop used 0 to 59 seconds of a minute, and clang 3 of each. The
    // 0.5 to 6.5 of vite came eight times, which makes 196, and then 0.5 to 3.5.
    let first = try store.programReport(for: period(0, 60))
    #expect(first.period == period(0, 60))
    #expect(first.programs.map(\.program) == ["Docker Desktop", "clang", "vite"])
    #expect(first.programs.map(\.cpuSeconds) == [1770, 180, 204])
    #expect(first.programs.map(\.peakMemoryBytes) == [59_000_000, 3_000_000, 6_500_000])
  }

  @Test func `a minute that comes after its hour was joined is added to it`() throws {
    // Somebody set the clock back.
    try store.record([], load: [minute(0, ["git": 1, "vite": 20]), minute(1, ["vite": 4])])
    try store.joinMinutes(before: at(60))
    try store.record([], load: [minute(2, ["clang": 5, "git": 3, "vite": 9])])
    try store.joinMinutes(before: at(60))

    let programs = try everything()

    #expect(try rows(of: 60) == 0)
    #expect(programs.map(\.program) == ["clang", "git", "vite"])
    #expect(programs.map(\.cpuSeconds) == [5, 4, 33])
    #expect(programs.map(\.peakMemoryBytes) == [5_000_000, 3_000_000, 20_000_000])
    #expect(programs.map(\.bytesRead) == [50, 40, 330])
    #expect(programs.map(\.bytesWritten) == [500, 400, 3300])
  }

  @Test func `minutes are joined all together or not at all`() throws {
    try store.record([], load: [minute(0, ["vite": 1]), minute(1, ["vite": 2])])
    try Database(url: url).execute(
      """
      CREATE TRIGGER refusal BEFORE DELETE ON program_load
      BEGIN SELECT RAISE(ABORT, 'not now'); END
      """)

    #expect(throws: StoreError.self) { try store.joinMinutes(before: at(60)) }

    // With the hour in the file and the minutes too, everything would count twice.
    #expect(try everything().map(\.cpuSeconds) == [3])
  }

  @Test func `a report goes over the border between hours and minutes`() throws {
    let minutes = (-120..<60).map { number in
      let cpu: Double = number < -60 ? 100 : number < 0 ? 10 : 1
      return minute(Double(number), ["vite": cpu])
    }
    try store.record([], load: minutes)
    try store.joinMinutes(before: at(0))

    let report = try store.programReport(for: period(-30, 5))

    // Nobody can tell the half of an hour any more, so all of it counts, and the report says so.
    // It is 600 seconds in the hour and five in the minutes after it.
    #expect(report.period == period(-60, 5))
    #expect(report.programs.map(\.cpuSeconds) == [605])
    #expect(report.programs.map(\.peakMemoryBytes) == [10_000_000])
  }

  @Test func `around a moment there are a few minutes, and later the hour they were joined into`()
    throws
  {
    try store.record([], load: (0..<120).map { minute(Double($0), ["at \($0)": 1]) })
    let around = LoadHistory.period(around: at(40.5))

    let fresh = try store.programReport(for: around)
    try store.joinMinutes(before: at(60))
    let old = try store.programReport(for: around)

    #expect(fresh.period == period(38, 43))
    #expect(fresh.programs.map(\.program) == (38...42).map { "at \($0)" })
    #expect(old.period == period(0, 60))
    #expect(old.programs.count == 60)
  }

  @Test(arguments: [(0.0, 10.0, false), (0, 10.1, true), (10.9, 60, true), (11, 60, false)])
  func `what only touches a period is not in it`(start: Double, end: Double, isIn: Bool) throws {
    try store.record([], load: [minute(10, ["vite": 1])])

    let report = try store.programReport(for: period(start, end))

    #expect(report.period == (isIn ? period(10, 11) : nil))
    #expect(report.programs.count == (isIn ? 1 : 0))
    #expect(try store.loadHistory(of: period(start, end)).course.count == (isIn ? 1 : 0))
  }

  // MARK: Going

  @Test func `minutes, hours and starts older than the retention are dropped`() throws {
    try store.record([], load: [minute(-180, ["old": 1], startedAt: at(-200))])
    try store.record([], load: [minute(-60, ["recent": 1], startedAt: at(-70))])
    try store.joinMinutes(before: at(-50))
    try store.record([], load: [minute(-110, ["older minute": 1]), minute(0, ["now": 1])])

    try store.prune(before: at(-90))

    #expect(try everything().map(\.program) == ["now", "recent"])
    let history = try store.loadHistory(of: period(-1000, 60))
    #expect(history.course.flatMap { $0 }.count == 2)
    #expect(history.starts == [at(-70), Self.macStartedAt])
  }

  // MARK: Starts of the Mac

  @Test func `a start of the Mac is recorded once, though its clock is set again and again`() throws
  {
    // The start is worked out from the clock, so it moves with it: by three seconds every hour.
    let shifts = (0..<20).map { Double($0) * 3 }
    for (number, shift) in shifts.enumerated() {
      try store.record(
        [], load: [minute(Double(number * 60), ["vite": 1], startedAt: at(-1) + shift)])
    }

    #expect(try store.loadHistory(of: period(-60, 1440)).starts == [at(-1) + 57])
  }

  @Test func `a start more than five seconds away from the known ones is another start`() throws {
    for start in [at(-90), at(-50), at(-50) + 5, at(-20), at(-20) + 5.1, at(70)] {
      try store.record([], load: [minute(0, ["vite": 1], startedAt: start)])
    }

    // The first and the last one lie outside the period.
    #expect(
      try store.loadHistory(of: period(-60, 60)).starts == [at(-50) + 5, at(-20), at(-20) + 5.1])
  }

  @Test func `a start that hardly moved is not written again`() throws {
    let counter = try WriteCounter(url)
    var written: [Int?] = []
    for (number, shift) in [0, 0.000_002, 0.4, 0.1, 2].enumerated() {
      try store.record([], load: [minute(Double(number), ["vite": 1], startedAt: at(-1) + shift)])
      written.append(try counter.take()["starts"])
    }

    // The last one takes the place of the first.
    #expect(written == [1, nil, nil, nil, 2])
  }
}
