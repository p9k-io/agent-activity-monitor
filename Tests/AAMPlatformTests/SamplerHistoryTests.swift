import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

private func at(_ seconds: Double) -> Date { epoch.addingTimeInterval(seconds) }

/// A look at a made-up Mac, and what the Mac did since the look before.
private struct Step {
  /// Seconds awake, and then seconds asleep.
  var after = 10.0
  var asleep = 0.0
  /// How many of its four cores it kept busy.
  var cores = 2.0
  var pressure = MemoryPressure.normal
}

/// A Mac with one Session that runs a script nobody knows. The script takes half of all the CPU
/// time, holds 300 MB, and writes a million bytes a second. What it was started with, a value from
/// the environment and the title of the Session must not get into the history.
private struct MadeUpMac {
  /// When each look is taken, in seconds after the epoch.
  private(set) var times: [Double] = []
  private var snapshots: [Snapshot] = []
  private var counters: [MachineCounters] = []

  /// - Parameter start: When the first look is taken, which has nothing to compare with.
  init(from start: Double = 0, _ steps: [Step]) {
    var (time, awake, used) = (start, 1000.0, 5000.0)
    for (number, step) in ([Step(after: 0)] + steps).enumerated() {
      time += step.after + step.asleep
      awake += step.after
      used += step.after * step.cores
      times.append(time)
      let arguments = ["node", "/work/alpha/import-customers.js", "--token=correct-horse"]
      snapshots.append(
        Snapshot(
          takenAt: at(time),
          processes: [
            .make(
              100, path: "/opt/bin/claude", cpu: .seconds(awake / 10), startedAfter: -7200,
              markers: ["ACCOUNT": "battery-staple"]),
            .make(
              101, parent: 100, path: "/opt/bin/node", arguments: arguments,
              cpu: .seconds(used / 2), footprint: 300 << 20,
              disk: DiskBytes(read: 0, written: UInt64(awake * 1_000_000)), startedAfter: -7200),
          ], awake: .seconds(awake)))
      counters.append(
        MachineCounters(
          takenAt: at(time), startedAt: at(-9000), awake: .seconds(awake), cores: 4,
          busyTicks: UInt64((used * 100).rounded()), totalTicks: UInt64((awake * 400).rounded()),
          disk: DiskBytes(read: UInt64(awake * 500_000), written: UInt64(awake * 3_000_000)),
          memory: MachineMemory(
            physical: 16 << 30, used: UInt64(number) << 30, swapUsed: 0, freed: nil,
            pressure: step.pressure)))
    }
  }

  func sampler(store: Store?) -> Sampler {
    let source = ScriptedSource(snapshots)
    return Sampler(
      source: source,
      observer: Observer(source: source, adapters: [ClaudeLike(title: "Raise the salaries")]),
      machine: ScriptedMachine(counters), store: store, ownUser: 501)
  }
}

/// What the looks leave in the history of programs and of the whole Mac, and when it is written.
struct SamplerHistoryTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  static let day: Double = 24 * 3600

  /// What is in the file about the time between two moments.
  func report(_ start: Double, _ end: Double) throws -> ProgramReport {
    try Store(url: url).programReport(for: DateInterval(start: at(start), end: at(end)))
  }

  /// Everything there is in the history, written out. What is added up in another order may differ
  /// in the last digits, so those are left out.
  func everything() throws -> [String] {
    try Store(url: url).locked { database in
      try [
        """
        SELECT printf('%s of %s: %.6f s, %d, %d', kind, minute, cpu_seconds, peak_rss, peak_memory)
        FROM history ORDER BY 1
        """,
        """
        SELECT printf('%s at %s: %.6f s, %d, %d, %d', program, start, cpu_seconds, peak_memory,
                      bytes_read, bytes_written)
        FROM program_load ORDER BY 1
        """,
        """
        SELECT printf('Mac at %s: %.6f %%, %.6f %%, %d, %d, %d, %s', minute, cpu_percent,
                      peak_cpu_percent, memory_used, bytes_read, bytes_written, overload)
        FROM machine_load ORDER BY 1
        """,
        "SELECT printf('started at %s', started_at) FROM starts",
      ].flatMap { try database.rows($0) { $0.text(0) } }
    }
  }

  /// At which looks rows of each table were written.
  private func writes(
    _ mac: MadeUpMac, refusingAt isRefused: (Double) -> Bool = { _ in false }
  ) async throws -> [String: [Double]] {
    _ = try Store(url: url)
    let counter = try WriteCounter(url)
    var writes: [String: [Double]] = [:]
    try await run(mac, refusingAt: isRefused) { time, _ in
      for table in try counter.take().keys { writes[table, default: []].append(time) }
    }
    return writes
  }

  /// Lets a Sampler take all looks.
  ///
  /// - Parameters:
  ///   - isRefused: Whether nothing can be written about the load at a look. What Sessions used
  ///     comes before that in the same go, so it is there already when it fails.
  ///   - then: What to do after each look.
  private func run(
    _ mac: MadeUpMac, refusingAt isRefused: (Double) -> Bool = { _ in false },
    flushing: Bool = false, then: (Double, Sampler) async throws -> Void = { _, _ in }
  ) async throws {
    let sampler = mac.sampler(store: try Store(url: url))
    let other = try Database(url: url)
    for time in mac.times {
      let isRefused = isRefused(time)
      if isRefused {
        try other.execute(
          """
          CREATE TRIGGER refusal BEFORE INSERT ON machine_load
          BEGIN SELECT RAISE(ABORT, 'not now'); END
          """)
      }
      _ = await sampler.tick()
      if isRefused { try other.execute("DROP TRIGGER refusal") }
      try await then(time, sampler)
    }
    if flushing { await sampler.flush() }
  }

  // MARK: When it is written

  @Test(arguments: [(35.0, 10.0, [65.0, 125, 185]), (0, 3, [60, 120, 180])])
  func `a minute is written by the first look after it, together with that of the Sessions`(
    start: Double, interval: Double, expected: [Double]
  ) async throws {
    let looks = Array(repeating: Step(after: interval), count: Int((190 - start) / interval))

    let writes = try await writes(MadeUpMac(from: start, looks))

    for table in ["program_load", "machine_load", "history"] {
      #expect(writes[table] == expected, "\(table)")
    }
    #expect(writes["starts"] == [expected[0]])
  }

  @Test func `while the Mac is overloaded, every look is in the file at once`() async throws {
    let mac = MadeUpMac(Array(repeating: Step(cores: 3.8), count: 13))
    let sampler = mac.sampler(store: try Store(url: url))

    var found: [Double: Double] = [:]
    for time in mac.times {
      _ = await sampler.tick()
      // What is known of the minute the look was in: seconds of CPU time.
      let start = (time / 60).rounded(.up) * 60 - 60
      let known = try report(start, start + 60).programs.reduce(0) { $0 + $1.cpuSeconds }
      if known > 0 { found[time] = known.rounded() }
    }

    // The overload is found at second 70. From then on the running minute is there after every
    // look, and it is there once when it is over.
    #expect(
      found == [60: 228, 70: 38, 80: 76, 90: 114, 100: 152, 110: 190, 120: 228, 130: 38])
    let history = try Store(url: url).loadHistory(of: DateInterval(start: epoch, duration: 180))
    #expect(history.course.map { $0.map { $0.cpuPercent.rounded() } } == [[95, 95, 95]])
    // It began before it was found.
    #expect(history.overloads.map(\.period) == [DateInterval(start: epoch, duration: 180)])
    #expect(history.overloads.map(\.causes) == [[.cpu]])
  }

  @Test
  func `so it is while memory is short, and what Sessions used is still written once a minute`()
    async throws
  {
    // Not long enough for an overload.
    let short = Array(repeating: Step(pressure: .warning), count: 4)
    let looks = [Step(), Step()] + short + Array(repeating: Step(), count: 12)

    let writes = try await writes(MadeUpMac(looks))

    #expect(writes["program_load"] == [30, 40, 50, 60, 120, 180])
    #expect(writes["machine_load"] == [30, 40, 50, 60, 120, 180])
    #expect(writes["history"] == [60, 120, 180])
  }

  @Test func `before the app quits, the minute that is not over is written as well`() async throws {
    try await run(MadeUpMac(from: 50, [Step(), Step(), Step()]))
    #expect(try report(60, 120).programs.isEmpty)

    try await run(MadeUpMac(from: 50, [Step(), Step(), Step()]), flushing: true)

    #expect(try report(60, 120).programs.reduce(0) { $0 + $1.cpuSeconds }.rounded() == 40)
  }

  @Test func `without a store, what is known of the load does not pile up in memory`() async {
    let mac = MadeUpMac(Array(repeating: Step(), count: 30))
    let sampler = mac.sampler(store: nil)

    for _ in mac.times { _ = await sampler.tick() }

    // The last look ended with a minute, so not even that one is left.
    #expect(await sampler.historyBacklog == 0)
  }

  // MARK: When it cannot be written

  @Test func `what could not be written when a minute was over is written by the next look`()
    async throws
  {
    let writes = try await writes(MadeUpMac(Array(repeating: Step(), count: 18))) { $0 == 120 }

    for table in ["program_load", "machine_load", "history"] {
      #expect(writes[table] == [60, 130, 180], "\(table)")
    }
  }

  /// What a Session used is added to what is there already, so it must not come twice. On a Mac that
  /// is overloaded, every look writes.
  @Test(
    arguments: [2.0, 3.8],
    [[120.0], [70, 80], [60, 70, 80, 120, 130], Array(stride(from: 60, to: 160, by: 10))])
  func `in the end the history is the same as if nothing had been refused`(
    cores: Double, refused: [Double]
  ) async throws {
    let mac = MadeUpMac(Array(repeating: Step(cores: cores), count: 18))
    let undisturbed = try SamplerHistoryTests()
    try await undisturbed.run(mac)

    try await run(mac, refusingAt: refused.contains)

    #expect(try everything() == undisturbed.everything())
    #expect(try everything().contains { $0.hasSuffix("cpu") } == (cores == 3.8))
  }

  @Test func `of what a store does not take for long, the last hour is kept`() async throws {
    // Two and a half hours, and two minutes in which everything can be written.
    let mac = MadeUpMac(Array(repeating: Step(after: 30), count: 2 * 152))
    var backlog: [Double: Int] = [:]

    try await run(
      mac, refusingAt: { $0 <= 150 * 60 },
      then: { time, sampler in backlog[time / 60] = await sampler.historyBacklog })

    // An hour and the minute that runs, of the whole Mac and of two kinds of processes.
    #expect(backlog[89.5] == 61 * 3)
    #expect(backlog[149.5] == 61 * 3)
    #expect(backlog[152] == 0)
    // The store refused for the last time half a minute before the end.
    let history = try Store(url: url).loadHistory(
      of: DateInterval(start: epoch, end: at(152 * 60)), mostSteps: 1000)
    let minutes = history.course.joined().map { $0.period.start.timeIntervalSince(epoch) / 60 }
    #expect(minutes == (89...151).map(Double.init))
    let ofSessions = try Store(url: url).locked { database in
      try database.rows("SELECT DISTINCT minute FROM history ORDER BY minute") {
        $0.date(0).timeIntervalSince(epoch) / 60
      }
    }
    #expect(ofSessions == (89...152).map(Double.init))
  }

  /// It can take two seconds to say no, and gets everything that waits each time.
  @Test func `a store that goes on refusing is asked once a minute`() async throws {
    let writes = try await writes(MadeUpMac(Array(repeating: Step(), count: 30))) { $0 < 190 }

    // It refused from 60 to 110 at every look, and then at 170.
    for table in ["program_load", "machine_load", "history"] {
      #expect(writes[table] == [230, 240, 300], "\(table)")
    }
  }

  // MARK: What is written

  @Test func `a minute says who took what, by names that may be stored`() async throws {
    try await run(MadeUpMac(Array(repeating: Step(), count: 6)))

    let report = try report(0, 60)
    let totals = report.programs.map {
      ProgramTotal(
        program: $0.program, cpuSeconds: $0.cpuSeconds.rounded(),
        peakMemoryBytes: $0.peakMemoryBytes >> 20, bytesRead: $0.bytesRead / 1_000_000,
        bytesWritten: $0.bytesWritten / 1_000_000)
    }

    // Two cores for a minute: one of them the script, a tenth of one the agent. At the last look
    // the Mac held six gigabytes.
    #expect(
      totals == [
        ProgramTotal(
          program: "(not traced)", cpuSeconds: 54, peakMemoryBytes: 6 * 1024 - 300, bytesRead: 30,
          bytesWritten: 120),
        ProgramTotal(
          program: "Claude Code", cpuSeconds: 6, peakMemoryBytes: 0, bytesRead: 0,
          bytesWritten: 0),
        ProgramTotal(
          program: "node", cpuSeconds: 60, peakMemoryBytes: 300, bytesRead: 0, bytesWritten: 60),
      ])
    let bytes = try ["", "-wal"].reduce(into: Data()) { bytes, suffix in
      bytes += try Data(contentsOf: URL(fileURLWithPath: url.path + suffix))
    }
    for text in ["import-customers", "correct-horse", "battery-staple"] {
      #expect(bytes.range(of: Data(text.utf8)) == nil, "\(text)")
    }
    // The title is in the file, because the Session is called by it, but not in this history. These
    // are all the texts there are in it.
    #expect(bytes.range(of: Data("Raise the salaries".utf8)) != nil)
    let texts = try Store(url: url).locked { database in
      try database.rows(
        """
        SELECT program FROM program_load
        UNION SELECT overload FROM machine_load WHERE overload IS NOT NULL ORDER BY 1
        """
      ) { $0.text(0) }
    }
    #expect(texts == ["(not traced)", "Claude Code", "node"])
  }

  @Test func `a night of sleep leaves a gap and not a flat line of zeros`() async throws {
    let night = 8.0 * 3600
    let evening = Array(repeating: Step(), count: 13)
    let morning = [Step(asleep: night)] + Array(repeating: Step(), count: 11)

    try await run(MadeUpMac(evening + morning), flushing: true)

    let all = DateInterval(start: epoch, end: at(night + 300))
    let history = try Store(url: url).loadHistory(of: all, mostSteps: 1000)
    // The first look of the morning tells of its last ten seconds.
    #expect(
      history.course.map { $0.map { $0.period.start.timeIntervalSince(epoch) } }
        == [[0, 60, 120], [night + 120, night + 180, night + 240]])
    #expect(history.course.joined().allSatisfy { $0.cpuPercent.rounded() == 50 })
    // Two cores for the 250 seconds somebody looked at.
    let used = try report(0, night + 300).programs.reduce(0) { $0 + $1.cpuSeconds }
    #expect(used.rounded() == 500)
  }

  @Test func `an app that is started again in the same minute does not count it twice`()
    async throws
  {
    try await run(MadeUpMac(Array(repeating: Step(), count: 4)), flushing: true)

    // It comes back three seconds later, and looks for the last seventeen seconds of the minute.
    try await run(MadeUpMac(from: 43, [Step()] + Array(repeating: Step(), count: 8)))

    // The larger part of the first minute is kept, and the next one is there as a whole.
    #expect(try report(0, 60).programs.reduce(0) { $0 + $1.cpuSeconds }.rounded() == 80)
    #expect(try report(60, 120).programs.reduce(0) { $0 + $1.cpuSeconds }.rounded() == 120)
  }

  @Test func `minutes are joined into hours after three days, and all goes after thirty`()
    async throws
  {
    let ages = [31.0, 29, 3.1, 2.9]
    let store = try Store(url: url)
    for age in ages {
      try store.record(
        [],
        load: [
          LoadMinute(
            machine: MachineMinute(
              start: at(-age * Self.day), cpuPercent: age, peakCPUPercent: age, memoryUsed: 0,
              swapUsed: 0, pressure: .normal, bytesRead: 0, bytesWritten: 0),
            programs: [
              ProgramTotal(
                program: "\(age)", cpuSeconds: 1, peakMemoryBytes: 0, bytesRead: 0, bytesWritten: 0)
            ], macStartedAt: at(-age * Self.day))
        ])
    }

    try await run(MadeUpMac([]))

    let rows = try store.locked { database in
      try database.rows("SELECT program, span FROM program_load ORDER BY program") {
        "\($0.text(0)): \($0.integer(1))"
      }
    }
    #expect(rows == ["2.9: 60", "29.0: 3600", "3.1: 3600"])
    let all = DateInterval(start: at(-40 * Self.day), end: epoch)
    let history = try store.loadHistory(of: all, mostSteps: 100_000)
    #expect(history.course.joined().map(\.cpuPercent) == [29, 3.1, 2.9])
    #expect(history.starts == ages.dropFirst().map { at(-$0 * Self.day) })
  }
}
