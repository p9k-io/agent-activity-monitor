import AAMCore
import Foundation
import Testing

/// How the recorded minutes are read: as a course to draw, as the times the Mac was overloaded, and
/// as a list of the heaviest programs.
struct LoadHistoryTests {
  static let day: TimeInterval = 24 * 3600

  func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  func period(_ start: Double, _ end: Double) -> DateInterval {
    DateInterval(start: at(start), end: at(end))
  }

  /// A minute so many minutes after the epoch.
  func minute(
    _ number: Double, cpu: Double = 10, peak: Double? = nil, memory: UInt64 = 1000,
    swap: UInt64 = 0, pressure: MemoryPressure = .normal, read: UInt64 = 0, written: UInt64 = 0,
    overload: Set<Overload.Cause> = []
  ) -> MachineMinute {
    MachineMinute(
      start: at(number), cpuPercent: cpu, peakCPUPercent: peak ?? cpu, memoryUsed: memory,
      swapUsed: swap, pressure: pressure, bytesRead: read, bytesWritten: written,
      overload: overload)
  }

  // MARK: The course

  @Test func `a short time is shown minute by minute`() {
    let history = LoadHistory(
      of: period(0, 60),
      minutes: [
        minute(0, cpu: 20, peak: 90, memory: 5000, swap: 10, pressure: .warning, read: 600),
        minute(1, cpu: 30, peak: 40, memory: 6000, written: 1200),
      ], starts: [])

    #expect(
      history.course == [
        [
          LoadHistory.Step(
            period: period(0, 1), cpuPercent: 20, peakCPUPercent: 90, memoryUsed: 5000,
            swapUsed: 10, pressure: .warning, readPerSecond: 10, writtenPerSecond: 0),
          LoadHistory.Step(
            period: period(1, 2), cpuPercent: 30, peakCPUPercent: 40, memoryUsed: 6000,
            swapUsed: 0, pressure: .normal, readPerSecond: 0, writtenPerSecond: 20),
        ]
      ])
  }

  @Test func `several minutes in one step keep the average, and the worst of them`() {
    // A day goes in steps of five minutes.
    let history = LoadHistory(
      of: period(0, 1440),
      minutes: [
        minute(0, cpu: 10, peak: 15, memory: 5000, swap: 30, read: 3000),
        minute(1, cpu: 100, peak: 100, memory: 9000, pressure: .critical, written: 6000),
        minute(2, cpu: 10, peak: 20, memory: 7000, swap: 20, pressure: .warning),
        minute(3, cpu: 40, peak: 60, memory: 6000), minute(4, cpu: 40, peak: 60, memory: 6000),
        minute(5, cpu: 5, memory: 4000),
      ], starts: [])

    #expect(
      history.course == [
        [
          LoadHistory.Step(
            period: period(0, 5), cpuPercent: 40, peakCPUPercent: 100, memoryUsed: 9000,
            swapUsed: 30, pressure: .critical, readPerSecond: 10, writtenPerSecond: 20),
          LoadHistory.Step(
            period: period(5, 10), cpuPercent: 5, peakCPUPercent: 5, memoryUsed: 4000,
            swapUsed: 0, pressure: .normal, readPerSecond: 0, writtenPerSecond: 0),
        ]
      ])
  }

  @Test func `the course is interrupted while nobody looked`() {
    let night = 8 * 60.0
    let minutes = [0, 1, 2, night, night + 1].map { minute($0) }

    let history = LoadHistory(of: period(0, night + 5), minutes: minutes, starts: [])

    // It would otherwise be drawn as a straight line from the evening to the morning.
    #expect(
      history.course.map { $0.map(\.period) } == [
        [period(0, 2), period(2, 4)], [period(night, night + 2)],
      ])
  }

  @Test func `minutes nobody knows do not count as quiet ones`() {
    let known = [minute(0, cpu: 80, written: 6000), minute(4, cpu: 60, written: 6000)]

    let step = LoadHistory(of: period(0, 1440), minutes: known, starts: []).course.first?.first

    #expect(step?.cpuPercent == 70)
    #expect(step?.writtenPerSecond == 100)
  }

  @Test(arguments: [(1.0, 5.0), (7, 60), (30, 180)])
  func `a longer time has longer steps, so that they stay few enough to draw`(
    days: Double, length: Double
  ) {
    // From midnight on: the epoch is eight hours later.
    let all = (0..<Int(days * 1440)).map { minute(Double($0) - 480) }

    let history = LoadHistory(of: period(-480, days * 1440 - 480), minutes: all, starts: [])

    #expect(history.course.count == 1)
    #expect(history.course.first?.count == Int(days * 1440 / length))
    #expect(history.course.first?.allSatisfy { $0.period.duration == length * 60 } == true)
  }

  @Test func `steps go by the clock and stay where they are as time goes on`() {
    // The epoch is a full hour, and the app was started three minutes after it.
    let minutes = (3..<12).map { minute(Double($0)) }

    let first = LoadHistory(of: period(-1433, 7), minutes: Array(minutes[..<4]), starts: [])
    let later = LoadHistory(of: period(-1428, 12), minutes: minutes, starts: [])

    #expect(first.course.map { $0.map(\.period) } == [[period(0, 5), period(5, 10)]])
    #expect(
      later.course.map { $0.map(\.period) } == [[period(0, 5), period(5, 10), period(10, 15)]])
  }

  // MARK: What is marked in it

  @Test func `an overload goes on over minutes that follow each other`() {
    let minutes = [
      minute(0), minute(1, overload: [.cpu]), minute(2, overload: [.cpu, .memory]),
      minute(3, overload: [.memory]), minute(4), minute(5, overload: [.cpu]),
      // The Mac slept, and what is on the other side is another one.
      minute(90, overload: [.cpu]), minute(91),
    ]

    let history = LoadHistory(of: period(0, 1440), minutes: minutes, starts: [])

    // To the minute, however long the steps of the course are.
    #expect(
      history.overloads == [
        LoadHistory.OverloadedTime(period: period(1, 4), causes: [.cpu, .memory]),
        LoadHistory.OverloadedTime(period: period(5, 6), causes: [.cpu]),
        LoadHistory.OverloadedTime(period: period(90, 91), causes: [.cpu]),
      ])
  }

  @Test func `starts of the Mac are marked in the course`() {
    #expect(
      LoadHistory(of: period(0, 60), minutes: [], starts: [at(3), at(9)]).starts == [at(3), at(9)])
  }

  // MARK: The heaviest programs

  static let vite = ProgramTotal(
    program: "vite", cpuSeconds: 50, peakMemoryBytes: 100, bytesRead: 900, bytesWritten: 7)
  static let docker = ProgramTotal(
    program: "Docker Desktop", cpuSeconds: 20, peakMemoryBytes: 900, bytesRead: 0, bytesWritten: 5)
  static let git = ProgramTotal(
    program: "git", cpuSeconds: 20, peakMemoryBytes: 50, bytesRead: 0, bytesWritten: 9)
  static let others = ProgramTotal(
    program: "(other programs)", cpuSeconds: 30, peakMemoryBytes: 400, bytesRead: 0,
    bytesWritten: 6)
  static let untraced = ProgramTotal(
    program: "(not traced)", cpuSeconds: 99, peakMemoryBytes: 999, bytesRead: 0, bytesWritten: 99)

  @Test(arguments: [
    (ProgramReport.Order.cpuTime, [vite, docker, git, others, untraced]),
    (.peakMemory, [docker, vite, git, others, untraced]),
    (.bytesWritten, [git, vite, docker, others, untraced]),
  ])
  func `programs can be sorted by what they took, and what is no program comes last`(
    order: ProgramReport.Order, expected: [ProgramTotal]
  ) {
    let report = ProgramReport(
      period: nil, programs: [Self.untraced, Self.git, Self.others, Self.docker, Self.vite])

    #expect(report.sorted(by: order).map(\.program) == expected.map(\.program))
  }

  @Test func `what went on at a moment is told by the five minutes around it`() {
    #expect(LoadHistory.period(around: at(10).addingTimeInterval(42)) == period(8, 13))
    #expect(LoadHistory.period(around: at(10)) == period(8, 13))
  }
}
