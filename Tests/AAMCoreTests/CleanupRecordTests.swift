import AAMCore
import Foundation
import Testing

/// What the journal keeps of a Cleanup.
struct CleanupRecordTests {
  static let megabyte: UInt64 = 1 << 20

  func record(
    _ cause: CleanupRecord.Cause = .person, ended: [ProcessRecord] = []
  ) -> CleanupRecord {
    CleanupRecord(
      id: "c1", at: epoch, cause: cause, things: 1, ended: ended,
      outcome: CleanupRequest.Outcome(ended: ended.count, endedByForce: 0, survived: 1, refused: 0),
      usedBefore: 900, usedAfter: 700)
  }

  static func tool(_ pid: Int32, _ path: String, _ megabytes: UInt64) -> ProcessRecord {
    .make(pid, path: path, footprint: megabytes * megabyte)
  }

  @Test func `programs are named once, what held most memory together comes first`() {
    let record = record(ended: [
      Self.tool(1, "/opt/bin/node", 40), Self.tool(2, "/opt/bin/worker", 60),
      Self.tool(3, "/opt/bin/node", 30), Self.tool(4, "/opt/bin/adder", 60),
    ])

    #expect(record.programs == ["node", "adder", "worker"])
    #expect(record.heldBytes == 190 * Self.megabyte)
  }

  /// What a script is called comes from a command line, and those are never stored.
  @Test func `a script is recorded as what runs it`() {
    let script = ProcessRecord.make(
      1, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"])

    #expect(record(ended: [script]).programs == ["node"])
  }

  @Test func `what several Cleanups come to leaves out what was before a moment`() {
    func record(_ secondsAgo: TimeInterval, _ bytes: UInt64) -> CleanupRecord {
      CleanupRecord(
        id: "c\(secondsAgo)", at: epoch - secondsAgo, cause: .person, things: 1, programs: [],
        outcome: CleanupRequest.Outcome(ended: 1, endedByForce: 0, survived: 0, refused: 0),
        heldBytes: bytes, usedBefore: nil, usedAfter: nil)
    }
    let journal = [record(0, 5), record(60, 7), record(61, 100)]

    #expect(
      CleanupTotal(of: journal, since: epoch - 60) == CleanupTotal(cleanups: 2, heldBytes: 12))
    #expect(CleanupTotal(of: [], since: epoch) == CleanupTotal(cleanups: 0, heldBytes: 0))
  }

  /// What ends minutes after its Cleanup was over is written down then, and another one may have
  /// come in between.
  @Test func `a journal has the latest first, and each Cleanup once`() {
    func record(_ id: String, _ secondsAgo: TimeInterval, _ bytes: UInt64) -> CleanupRecord {
      CleanupRecord(
        id: id, at: epoch - secondsAgo, cause: .person, things: 1, programs: [],
        outcome: CleanupRequest.Outcome(ended: 1, endedByForce: 0, survived: 0, refused: 0),
        heldBytes: bytes, usedBefore: nil, usedAfter: nil)
    }
    var journal: [CleanupRecord] = []

    for entry in [record("a", 90, 1), record("c", 10, 3), record("b", 60, 2)] {
      journal.write(entry)
    }
    #expect(journal.map(\.id) == ["c", "b", "a"])

    journal.write(record("b", 60, 5))
    #expect(journal.map(\.id) == ["c", "b", "a"])
    #expect(journal.map(\.heldBytes) == [3, 5, 1])
  }

  @Test func `no more than twenty programs are named`() {
    let ended = (1...30).map { Self.tool($0, "/opt/bin/tool-\($0)", UInt64($0)) }

    let record = record(ended: ended)

    #expect(record.programs == (11...30).reversed().map { "tool-\($0)" })
    #expect(record.heldBytes == 465 * Self.megabyte)
  }

  static let causes: [(cause: CleanupRecord.Cause, written: String)] = [
    (.person, "person"), (.rule(.leftovers), "rule:leftovers"),
    (.rule(.idleDevServers), "rule:idleDevServers"), (.request("1a2b3c4d"), "request:1a2b3c4d"),
    (.request("a:b"), "request:a:b"),
  ]

  @Test(arguments: causes)
  func `the cause is written as one word`(cause: CleanupRecord.Cause, written: String) throws {
    #expect(cause.rawValue == written)
    #expect(CleanupRecord.Cause(rawValue: written) == cause)

    let record = record(cause)
    let json = try JSONEncoder().encode(record)
    #expect(String(decoding: json, as: UTF8.self).contains("\"\(written)\""))
    #expect(try JSONDecoder().decode(CleanupRecord.self, from: json) == record)
  }

  @Test(arguments: ["", "somebody", "person:", "rule", "rule:everything", "request"])
  func `a cause nobody knows is none`(written: String) {
    #expect(CleanupRecord.Cause(rawValue: written) == nil)
  }
}
