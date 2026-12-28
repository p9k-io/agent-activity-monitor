import AAMCore
import Foundation
import Testing

/// What is told about the whole chart, and in which order its programs are listed.
struct HistoryWordingTests {
  static let british = Locale(identifier: "en_GB")

  /// The epoch is 9:00 on 15 January in Prague.
  static func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  static func minute(
    _ number: Double, cpu: Double = 10, memory: UInt64 = 1 << 30, written: UInt64 = 0,
    overload: Set<Overload.Cause> = []
  ) -> MachineMinute {
    MachineMinute(
      start: at(number), cpuPercent: cpu, peakCPUPercent: cpu, memoryUsed: memory, swapUsed: 0,
      pressure: .normal, bytesRead: 0, bytesWritten: written, overload: overload)
  }

  static func sentence(
    _ resource: Resource, _ period: HistoryPeriod, _ minutes: [MachineMinute],
    starts: [Double] = []
  ) -> String {
    let interval = period.interval(until: at(240))
    return LoadHistory(of: interval, minutes: minutes, starts: starts.map(at)).sentence(
      about: resource, over: period, now: interval.end, calendar: MomentWordingTests.calendar(),
      locale: british)
  }

  // MARK: The chart in a sentence

  @Test func `the chart is told in a sentence, with its highest step`() {
    let minutes = [
      Self.minute(-900, cpu: 42), Self.minute(110, cpu: 95.4, overload: [.cpu]),
      Self.minute(112, overload: [.memory]), Self.minute(200, cpu: 50),
    ]

    #expect(
      Self.sentence(.cpu, .day, minutes, starts: [-62])
        == "CPU in the last 24 hours: 53 % at most, today 10:50–10:55; 2 overloads; "
        + "the Mac started today at 7:58.")
  }

  @Test func `each resource is told in its own unit, and each period by its own steps`() {
    let minutes = [Self.minute(-2000), Self.minute(0, memory: 12 << 30, written: 6_000_000_000)]

    #expect(
      Self.sentence(.memory, .week, minutes)
        == "Memory in the last 7 days: 12 GB at most, today 9:00–10:00; no overload.")
    #expect(
      Self.sentence(.disk, .month, minutes)
        == "Disk in the last 30 days: 100 MB/s at most, today 7:00–10:00; no overload.")
  }

  @Test func `a few starts are told one by one, and of many the last`() {
    let minutes = [Self.minute(0, overload: [.cpu])]
    func ending(_ starts: [Double]) -> String? {
      Self.sentence(.cpu, .week, minutes, starts: starts).components(separatedBy: "; ").last
    }

    #expect(ending([]) == "1 overload.")
    #expect(ending([-1500, -62]) == "the Mac started yesterday at 8:00 and today at 7:58.")
    #expect(
      ending([-2868, -1500, -62])
        == "the Mac started 13 Jan at 9:12, yesterday at 8:00 and today at 7:58.")
    #expect(
      ending([-2900, -2868, -1500, -62])
        == "the Mac started 4 times, the last time today at 7:58.")
  }

  @Test func `without a history that is what is told`() {
    #expect(
      Self.sentence(.cpu, .month, []) == "CPU in the last 30 days: nothing is recorded.")
  }

  // MARK: The order of the programs

  static func total(
    _ program: String, cpu: Double, memory: UInt64, read: UInt64, written: UInt64
  ) -> ProgramTotal {
    ProgramTotal(
      program: program, cpuSeconds: cpu, peakMemoryBytes: memory, bytesRead: read,
      bytesWritten: written)
  }

  static let programs = [
    total(ProgramTotal.untraced, cpu: 99, memory: 0, read: 0, written: 50),
    total("git", cpu: 20, memory: 50, read: 0, written: 9),
    total(ProgramTotal.others, cpu: 1, memory: 400, read: 0, written: 0),
    total("vite", cpu: 50, memory: 100, read: 900, written: 7),
    total("clang", cpu: 20, memory: 900, read: 3, written: 8),
  ]

  static let orders: [(order: ProgramReport.Order, mostFirst: [String], leastFirst: [String])] = [
    (.cpuTime, ["vite", "clang", "git"], ["clang", "git", "vite"]),
    (.peakMemory, ["clang", "vite", "git"], ["git", "vite", "clang"]),
    (.bytesWritten, ["git", "clang", "vite"], ["vite", "clang", "git"]),
    (.bytesMoved, ["vite", "clang", "git"], ["git", "clang", "vite"]),
  ]

  @Test(arguments: orders)
  func `turned around the least comes first, and what is no program is last either way`(
    order: ProgramReport.Order, mostFirst: [String], leastFirst: [String]
  ) {
    let rests = [ProgramTotal.others, ProgramTotal.untraced]
    var comparator = ProgramOrder(by: order)

    #expect(Self.programs.sorted(using: comparator).map(\.program) == mostFirst + rests)
    // What a second click on the column does.
    comparator.order = .forward
    #expect(Self.programs.sorted(using: comparator).map(\.program) == leastFirst + rests)
  }
}
