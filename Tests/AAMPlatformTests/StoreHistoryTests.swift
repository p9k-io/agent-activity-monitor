import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What a person sees after choosing a time in the chart, read from the store.
struct StoreHistoryTests {
  let scratch: TemporaryDirectory
  let url: URL
  let store: Store

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
    store = try Store(url: url)
  }

  static let mac = MachineSize(cores: 12, memory: 24 << 30)

  func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  func period(_ start: Double, _ end: Double) -> DateInterval {
    DateInterval(start: at(start), end: at(end))
  }

  /// A minute so many minutes after the epoch.
  ///
  /// - Parameters:
  ///   - programs: What share of the cores each program used while somebody looked, in percent of
  ///     one core.
  ///   - watched: For how many seconds of the minute somebody looked.
  func minute(
    _ number: Double, _ programs: [String: Double] = ["vite": 100], watched: Double = 60,
    memory: UInt64 = 1 << 30, moved: (read: UInt64, written: UInt64) = (0, 0),
    overload: Set<Overload.Cause> = [], startedAt: Double = -10_000
  ) -> LoadMinute {
    let cores = programs.values.reduce(0, +)
    // Each program has the same part in what was read and written as in the CPU time.
    func part(_ share: Double, of bytes: UInt64) -> UInt64 {
      UInt64((Double(bytes) * share / cores).rounded())
    }
    return LoadMinute(
      machine: MachineMinute(
        start: at(number), cpuPercent: cores / Double(Self.mac.cores),
        peakCPUPercent: cores / Double(Self.mac.cores), memoryUsed: memory, swapUsed: 0,
        pressure: .normal, bytesRead: moved.read, bytesWritten: moved.written,
        overload: overload),
      programs: programs.sorted { $0.key < $1.key }.map { name, share in
        ProgramTotal(
          program: name, cpuSeconds: share / 100 * watched, peakMemoryBytes: 1 << 20,
          bytesRead: part(share, of: moved.read), bytesWritten: part(share, of: moved.written))
      },
      macStartedAt: at(startedAt))
  }

  func record(_ minutes: [LoadMinute]) throws { try store.record([], load: minutes) }

  // MARK: Before a start

  @Test func `before a start these are the last five minutes that are known`() throws {
    // The Mac froze in minute 20, and minute 23 has both what was before the start and after it.
    try record((10...20).map { minute(Double($0), ["at \($0)": 100]) })
    try record([minute(23, ["after": 100], startedAt: 23.5), minute(24, startedAt: 23.5)])

    let time = try ChosenTime(.start(at(23.5)), in: store)

    #expect(time.programs.period == period(16, 21))
    #expect(time.programs.programs.map(\.program) == (16...20).map { "at \($0)" })
    #expect(time.machine?.period == period(16, 21))
  }

  @Test func `they may be from days before, and a minute that was over by then counts`() throws {
    try record([minute(0, ["first": 100]), minute(3, ["last": 100])])

    #expect(
      try ChosenTime(.start(at(5000)), in: store).programs.programs.map(\.program)
        == ["first", "last"])
    #expect(try store.lastMinute(before: at(4)) == at(3))
    #expect(try store.lastMinute(before: at(3.9)) == at(0))
  }

  @Test func `before the first start nothing is known`() throws {
    try record([minute(10, startedAt: 9)])

    let time = try ChosenTime(.start(at(9)), in: store)

    #expect(try store.lastMinute(before: at(9)) == nil)
    #expect(time.programs == ProgramReport(period: nil, programs: []))
    #expect(time.machine == nil)
    #expect(time.overloads.isEmpty)
  }

  // MARK: What adds up

  /// What the rows add up to for the CPU, in percent of the Mac, and for the disk.
  func sums(_ time: ChosenTime) -> (cpu: Double, disk: Double) {
    func sum(_ resource: Resource) -> Double {
      time.rows(by: resource, on: Self.mac).reduce(0) { $0 + $1.amount }
    }
    return (sum(.cpu) / Double(Self.mac.cores), sum(.disk))
  }

  @Test func `the programs add up to what the Mac used`() throws {
    try record([
      minute(0, ["vite": 300, "(not traced)": 60], moved: (600_000_000, 0)),
      minute(1, ["clang": 240, "(other programs)": 120, "vite": 480], moved: (0, 240_000_000)),
      minute(2, ["clang": 600], moved: (0, 60_000_000)),
    ])

    let time = try ChosenTime(.step(period(0, 5)), in: store)

    // 30, 70 and 50 % of the Mac, and 900 MB in three minutes.
    let machine = try #require(time.machine)
    #expect(abs(machine.cpuPercent - 50) < 0.001)
    #expect(abs(sums(time).cpu - machine.cpuPercent) < 0.001)
    #expect(abs(sums(time).disk - 5e6) < 1)
    #expect(
      time.rows(by: .cpu, on: Self.mac).map(\.text) == ["280 %", "260 %", "40 %", "20 %"])
  }

  @Test func `they add up as well when the app watched only a part of the time`() throws {
    // It was started in the middle of a minute and quit in the middle of another one. That was in
    // the first ten minutes of an hour, and later only the hour is known.
    try record(
      [minute(3, ["vite": 600], watched: 20, moved: (60_000_000, 0))]
        + (4..<9).map { minute(Double($0), ["clang": 120, "vite": 480], moved: (60_000_000, 0)) }
        + [minute(9, ["clang": 600], watched: 5, moved: (60_000_000, 0))])
    try store.joinMinutes(before: at(60))

    let time = try ChosenTime(.step(period(0, 5)), in: store)

    // Half of the Mac was busy while somebody looked. Over the hour it would be a twelfth.
    #expect(time.programs.period == period(0, 60))
    let machine = try #require(time.machine)
    #expect(abs(machine.cpuPercent - 50) < 0.001)
    #expect(abs(sums(time).cpu - 50) < 0.001)
    #expect(abs(sums(time).disk - 1e6) < 1)
    #expect(abs(machine.readPerSecond - 1e6) < 1)
  }

  @Test func `the list and the value of the Mac are about the same time`() throws {
    // Of the first hour only the sum is left, and what was chosen lies on both sides of its end.
    try record(
      (0..<60).map { minute(Double($0), ["early": 120], memory: 5 << 30) }
        + (60..<90).map { minute(Double($0), ["late": 1200], memory: 9 << 30) })
    try store.joinMinutes(before: at(60))

    let time = try ChosenTime(.step(period(58, 63)), in: store)

    #expect(time.programs.period == period(0, 63))
    // An hour at 10 % and three minutes at 100 %.
    #expect(abs((time.machine?.cpuPercent ?? 0) - 900.0 / 63) < 0.001)
    #expect(time.machine?.memoryUsed == 9 << 30)
    #expect(time.machine?.period == period(0, 63))
  }

  // MARK: Overloads

  @Test func `an overload is told as long as it was, also when only a part of it was chosen`()
    throws
  {
    try record(
      (0..<30).map { number in
        let causes: Set<Overload.Cause> =
          (8..<20).contains(number) ? [.cpu] : number == 25 ? [.memory] : []
        return minute(Double(number), overload: causes)
      })

    let inside = try ChosenTime(.step(period(10, 15)), in: store)
    let after = try ChosenTime(.step(period(20, 25)), in: store)

    #expect(
      inside.overloads == [LoadHistory.OverloadedTime(period: period(8, 20), causes: [.cpu])])
    // It ended when this step began, and the next one began when it was over.
    #expect(after.overloads.isEmpty)
    #expect(
      try ChosenTime(.step(period(0, 30)), in: store).overloads.map(\.causes) == [
        [.cpu], [.memory],
      ])
  }
}
