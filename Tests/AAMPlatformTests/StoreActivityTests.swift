import AAMCore
import AAMPlatform
import Foundation
import Testing

/// What is known about the work of processes, from one start of the app to the next.
struct StoreActivityTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  func at(_ seconds: TimeInterval) -> Date { epoch.addingTimeInterval(seconds) }

  /// What another connection finds after `memory` was saved, as when the app starts again.
  func reopened(_ memory: Memory) throws -> Memory {
    try Store(url: url).save(memory)
    return try Store(url: url).loadMemory()
  }

  @Test func `everything known about the work of a process is loaded back unchanged`() throws {
    var memory = Memory.empty
    memory.activity = [
      ProcessRecord.Key(pid: 1, startedAt: at(1.234567)): Memory.Activity(
        lastBusyAt: at(3700.125), isExact: true, busySince: at(3600.5), quiet: 0.037,
        cpu: .milliseconds(12_500), disk: 987_654_321,
        settled: Memory.Settled(bytes: 3 << 30, at: at(601.75))),
      ProcessRecord.Key(pid: 2, startedAt: at(2)): Memory.Activity(
        lastBusyAt: at(3600), isExact: false),
      // It wrote more than fits in the file, which nobody ever will.
      ProcessRecord.Key(pid: 3, startedAt: at(3)): Memory.Activity(
        lastBusyAt: at(3600), isExact: false, quiet: 0, disk: UInt64(Int64.max)),
    ]
    memory.activityAsOf = at(3700.25)
    memory.activityAwake = .milliseconds(7_200_500)

    #expect(try reopened(memory) == memory)
  }

  @Test func `an idle process is known again, however its CPU time is rounded`() throws {
    // CPU times are counted finer than a floating-point number of seconds can tell them.
    let processes = (0..<2000).map { index in
      ProcessRecord.make(
        Int32(1000 + index), path: "/opt/bin/worker",
        cpu: .nanoseconds(1 + Int64(index) * 987_654_321_987), startedAfter: -7200)
    }
    var memory = Memory.empty
    memory.catchUp(with: Snapshot(takenAt: at(0), processes: processes))
    memory.watch(Snapshot(takenAt: at(0), processes: processes), after: nil, ownUser: 501)

    var later = try reopened(memory)
    later.catchUp(with: Snapshot(takenAt: at(600), processes: processes))

    // Who has used less than before is taken for another program and forgotten.
    #expect(later.activity.count == 2000)
    #expect(later.activity.values.allSatisfy { $0.lastBusyAt == at(0) })
  }
}
