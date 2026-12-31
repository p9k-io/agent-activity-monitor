import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct StoreWriteTests {
  @Test(arguments: [false, true])
  func `regular activity updates touch only a fraction of the pages`(legacy: Bool) throws {
    let scratch = try TemporaryDirectory()
    let url = scratch.url.appendingPathComponent("aam.sqlite")
    let store = try Store(url: url)
    var memory = Memory.empty
    let keys = (1...1020).map { ProcessRecord.Key(pid: Int32($0), startedAt: epoch) }
    for key in keys {
      memory.activity[key] = Memory.Activity(
        lastBusyAt: epoch, isExact: false,
        cpu: key.pid.isMultiple(of: 10) ? .seconds(500) : .milliseconds(5),
        disk: 123456, settled: Memory.Settled(bytes: 12_345_678, at: epoch))
    }
    if legacy {
      try store.locked { db in
        try db.transaction(.writing) {
          for key in keys {
            try db.run(
              "INSERT INTO activity (pid, started_at, last_busy_at) VALUES (?, ?, ?)",
              .integer(Int64(key.pid)), .date(epoch), .date(epoch))
          }
        }
      }
    }
    try store.save(memory, now: epoch.addingTimeInterval(3600))
    func checkpoint() throws -> Int64 {
      try store.locked { db in
        try db.rows("PRAGMA wal_checkpoint(PASSIVE)") { $0.integer(1) }.first ?? 0
      }
    }
    _ = try checkpoint()
    for key in keys where key.pid.isMultiple(of: 10) {
      memory.activity[key]?.cpu += .seconds(1)
    }
    try store.save(memory, now: epoch.addingTimeInterval(3780))
    let frames = try checkpoint()
    #expect(frames > 0)
    #expect(frames <= 5)
    #expect(try Store(url: url).loadMemory() == memory)
  }
}
