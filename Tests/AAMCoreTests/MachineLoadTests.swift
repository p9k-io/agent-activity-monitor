import AAMCore
import Foundation
import Testing

extension MachineCounters {
  /// A reading of a made-up Mac with four cores, so many seconds after the first one.
  static func make(
    after seconds: TimeInterval, awake: Duration? = nil, busy: UInt64 = 0, total: UInt64 = 0,
    disk: DiskBytes = .zero, memoryUsed: UInt64 = 0, startedAt: Date = epoch, cores: Int = 4
  ) -> MachineCounters {
    MachineCounters(
      takenAt: epoch.addingTimeInterval(seconds), startedAt: startedAt,
      awake: awake ?? .seconds(seconds), cores: cores, busyTicks: busy, totalTicks: total,
      disk: disk,
      memory: MachineMemory(
        physical: 1_000, used: memoryUsed, swapUsed: 30, freed: 20, pressure: .warning))
  }
}

struct MachineLoadTests {
  @Test func `a load is what the counters gained between two readings`() throws {
    let load = try #require(
      MachineLoad(
        previous: .make(
          after: 0, busy: 1_000, total: 40_000, disk: DiskBytes(read: 500, written: 9_000)),
        current: .make(
          after: 10, busy: 4_000, total: 44_000, disk: DiskBytes(read: 2_500, written: 10_000))))

    // Four cores have 4,000 ticks in ten seconds, and 3,000 of them were spent working.
    #expect(load.cpuPercent == 75)
    #expect(load.readPerSecond == 200)
    #expect(load.writtenPerSecond == 100)
  }

  @Test func `everything but the gains is as the later reading says`() throws {
    // The system works out when it started from the clock, so that moves along when somebody
    // sets the clock.
    let later = MachineCounters.make(
      after: 10, total: 4_000, memoryUsed: 700, startedAt: epoch.addingTimeInterval(-60))
    let earlier = MachineCounters.make(after: 0, memoryUsed: 400, cores: 2)

    let load = try #require(MachineLoad(previous: earlier, current: later))

    #expect(load.takenAt == later.takenAt)
    #expect(load.startedAt == later.startedAt)
    #expect(load.cores == 4)
    #expect(load.memory == later.memory)
  }

  @Test func `two readings with no time awake between them say nothing about the load`() {
    let first = MachineCounters.make(after: 10, busy: 1_000, total: 4_000)
    let same = MachineCounters.make(after: 10, busy: 1_100, total: 4_400)
    let asleep = MachineCounters.make(after: 70, awake: .seconds(10), busy: 1_100, total: 4_400)

    #expect(MachineLoad(previous: first, current: same) == nil)
    #expect(MachineLoad(previous: first, current: asleep) == nil)
  }

  @Test func `ticks that did not move say nothing about the load`() {
    // The system may answer twice with the same figures when it is asked often.
    let load = MachineLoad(
      previous: .make(after: 0, busy: 1_000, total: 4_000),
      current: .make(after: 1, busy: 1_000, total: 4_000))

    #expect(load == nil)
  }

  @Test func `CPU use does not depend on how old the ticks are`() {
    // Two seconds went by, but the system answered with ticks from a second ago.
    let load = MachineLoad(
      previous: .make(after: 0, busy: 1_000, total: 4_000),
      current: .make(after: 2, busy: 1_300, total: 4_400))

    #expect(load?.cpuPercent == 75)
  }

  /// Ticks of one kind that a kernel which counts in 32 bits has counted.
  private func counted(_ ticks: UInt64) -> UInt64 {
    ticks % 4_294_967_296
  }

  @Test(
    arguments: [
      // The kind of tick that starts over between the readings: idle, then user, then both.
      (user: 1_000_000, idle: 4_294_966_796),
      (user: 4_294_966_296, idle: 1_000_000),
      (user: 4_294_966_296, idle: 4_294_966_796),
    ] as [(user: UInt64, idle: UInt64)])
  func `ticks that started over between two readings are still counted right`(
    user: UInt64, idle: UInt64
  ) throws {
    let system: UInt64 = 500_000
    let load = try #require(
      MachineLoad(
        previous: .make(after: 0, busy: user + system, total: user + system + idle),
        // Ten seconds of four cores: 2,000 ticks for programs, 1,000 for the system, 1,000 idle.
        current: .make(
          after: 10, busy: counted(user + 2_000) + system + 1_000,
          total: counted(user + 2_000) + system + 1_000 + counted(idle + 1_000))))

    #expect(load.cpuPercent == 75)
  }

  @Test func `a count that steps back by a few ticks has not started over`() {
    // The system reads the cores one by one while they work, so a sum can come out a little short.
    let before = MachineCounters.make(after: 0, busy: 1_000, total: 4_000)

    let idle = MachineLoad(previous: before, current: .make(after: 1, busy: 998, total: 4_400))
    let short = MachineLoad(previous: before, current: .make(after: 1, busy: 998, total: 3_996))

    #expect(idle?.cpuPercent == 0)
    #expect(short == nil)
  }

  @Test func `a Mac is never more than fully busy`() {
    let load = MachineLoad(
      previous: .make(after: 0, busy: 1_000, total: 4_000),
      current: .make(after: 1, busy: 1_400, total: 4_398))

    #expect(load?.cpuPercent == 100)
  }

  @Test func `eight hours of sleep between two readings dilute nothing`() throws {
    let night: TimeInterval = 8 * 3600

    // Awake for five seconds of it: two before it fell asleep and three after it woke up.
    let morning = try #require(
      MachineLoad(
        previous: .make(after: 0, awake: .seconds(500), busy: 1_000, total: 40_000),
        current: .make(
          after: night, awake: .seconds(505), busy: 2_000, total: 42_000,
          disk: DiskBytes(read: 5_000, written: 20_000))))

    #expect(morning.cpuPercent == 50)
    #expect(morning.readPerSecond == 1_000)
    #expect(morning.writtenPerSecond == 4_000)
  }

  @Test func `a load says how long the Mac was awake for it`() throws {
    // Ninety seconds apart by the clock, and asleep for eighty of them.
    let load = try #require(
      MachineLoad(
        previous: .make(after: 0, awake: .seconds(500)),
        current: .make(after: 90, awake: .seconds(510), total: 4_000)))

    #expect(load.awake == .seconds(10))
  }

  @Test func `a drive that went away took its counts along and moved nothing`() throws {
    let load = try #require(
      MachineLoad(
        previous: .make(
          after: 0, total: 4_000, disk: DiskBytes(read: 900_000, written: 1_000)),
        current: .make(after: 10, total: 8_000, disk: DiskBytes(read: 100, written: 6_000))))

    #expect(load.readPerSecond == 0)
    // The one that is left is counted on.
    #expect(load.writtenPerSecond == 500)
  }
}
