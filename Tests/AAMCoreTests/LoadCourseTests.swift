import AAMCore
import Foundation
import Testing

/// The small charts in Overview: how the last ten minutes went.
struct LoadCourseTests {
  static func load(
    after seconds: Double, cpu: Double = 0, gigabytes: UInt64 = 0, disk: Double = 0
  ) -> MachineLoad {
    MachineLoad(
      takenAt: epoch.addingTimeInterval(seconds), startedAt: epoch, awake: .seconds(3), cores: 8,
      cpuPercent: cpu,
      memory: MachineMemory(
        physical: 32 << 30, used: gigabytes << 30, swapUsed: 0, freed: nil, pressure: .normal),
      readPerSecond: disk / 4, writtenPerSecond: disk * 3 / 4)
  }

  func amounts(_ course: LoadCourse) -> [[Double]] {
    course.lines.map { $0.map(\.amount) }
  }

  @Test func `looks close together become one point with their average`() {
    let course = LoadCourse(
      of: .cpu,
      in: [
        Self.load(after: 0, cpu: 10), Self.load(after: 3, cpu: 20), Self.load(after: 9, cpu: 60),
        Self.load(after: 12, cpu: 40), Self.load(after: 21, cpu: 80), Self.load(after: 30),
      ])

    #expect(amounts(course) == [[30, 40, 80]])
    #expect(course.lines[0].map { $0.moment.timeIntervalSince(epoch) } == [9, 12, 21])
  }

  /// Drawing it costs more than anything else in a tile, and with a window open there is a look
  /// every 3 seconds.
  @Test func `it changes only when ten seconds are full, and then only at its end`() {
    let looks = (0..<200).map { Self.load(after: Double($0) * 3, cpu: Double($0 % 7) * 10) }

    let courses = (1...200).map { LoadCourse(of: .cpu, in: Array(looks.prefix($0))) }

    let changes = zip(courses, courses.dropFirst()).filter { $0 != $1 }.count
    #expect(changes == 59)
    #expect(courses[199].lines[0].count == 59)
    #expect(courses[195].lines[0] == Array(courses[199].lines[0].prefix(58)))
  }

  @Test func `where nobody has looked no line is drawn`() {
    let course = LoadCourse(
      of: .cpu,
      in: [0, 10, 70, 131, 141, 150].map { Self.load(after: $0, cpu: $0) })

    #expect(amounts(course) == [[0, 10, 70], [131, 141]])
  }

  @Test func `it is about ten minutes`() throws {
    let course = LoadCourse(
      of: .cpu, in: [Self.load(after: 500), Self.load(after: 590), Self.load(after: 600)])

    #expect(course.period.start == epoch.addingTimeInterval(-10))
    #expect(course.period.end == epoch.addingTimeInterval(590))
  }

  @Test func `the height stands for all there is, and of the disk for a round number`() {
    let looks = [
      Self.load(after: 0, cpu: 10, gigabytes: 4, disk: 130e6),
      Self.load(after: 10, cpu: 10, gigabytes: 4, disk: 4e6), Self.load(after: 20, disk: 900e6),
    ]

    #expect(LoadCourse(of: .cpu, in: looks).top == 100)
    #expect(LoadCourse(of: .memory, in: looks).top == Double(32 << 30))
    #expect(LoadCourse(of: .disk, in: looks).top == 150e6)
    #expect(amounts(LoadCourse(of: .disk, in: looks)) == [[130e6, 4e6]])
  }

  /// There is no number beside the chart that would tell one from the other.
  @Test(arguments: [300.0, 6e6, 20e6])
  func `a disk that rests does not look like one that works`(disk: Double) {
    let course = LoadCourse(
      of: .disk, in: [Self.load(after: 0, disk: disk), Self.load(after: 10, disk: disk)])

    #expect(course.top == 50e6)
  }

  @Test func `in the first ten seconds there is nothing to draw`() {
    for looks in [[], [Self.load(after: 1, gigabytes: 4)]] {
      let course = LoadCourse(of: .memory, in: looks)

      #expect(course.lines.isEmpty)
      #expect(course.top > 0)
    }
  }
}
