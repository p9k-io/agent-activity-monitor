import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam` tells about a process that nobody could measure: one of another user, when macOS gave
/// no answer about those. Whatever runs holds some memory, so it is not told that it holds none.
/// Everything here is made up.
struct UnmeasuredProcessTests {
  static let window = ProcessRecord.make(100, path: "/opt/bin/claude", footprint: 400 << 20)
  /// Of these two only the name is known. The first belongs to the Session.
  static let helper = ProcessRecord.make(102, parent: 100, path: "sudo", cwd: nil, user: 0)
  static let stranger = ProcessRecord.make(300, path: "exampled", cwd: nil, user: 0)
  /// It has given its memory back, so that it holds nothing is what is known about it.
  static let zombie = ProcessRecord.make(
    103, parent: 100, path: "example-worker", cwd: nil, zombie: true)

  static let monitor = Monitor(
    observer: Observer(
      source: ScriptedSource([.of(window, helper, zombie, stranger)]), adapters: [ClaudeLike()]),
    store: nil, ownUser: 501)

  func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(jsonText(value).utf8))
  }

  @Test func `what it uses is left out where it is explained`() throws {
    let row = try json(try #require(WhyReport(pid: 300, in: Self.monitor, over: 0)))

    for key in ["cpuPercent", "finishedChildrenCpuPercent", "memoryBytes", "residentBytes"] {
      #expect(row[key] == nil, "\(key)")
    }
    #expect(row["name"] == .string("exampled"))
  }

  @Test func `a zombie is known to hold nothing`() throws {
    let row = try json(try #require(WhyReport(pid: 103, in: Self.monitor, over: 0)))

    for key in ["cpuPercent", "finishedChildrenCpuPercent", "memoryBytes", "residentBytes"] {
      #expect(row[key] == .integer(0), "\(key)")
    }
  }

  /// `residentBytes` was in there from the beginning, and whoever reads it counts on it.
  @Test func `in a list of processes its memory is left out, and no key that was always there`()
    throws
  {
    let reading = Self.monitor.look().observation
    let group = try #require(reading.inventory.session(owning: 100))
    let all = try json(ProcessesReport(reading, includeUnattributed: true))
    let mine = try json(MineReport(takenAt: epoch, group: group))

    let rows = (all["unattributed"]?.array ?? []) + (mine["processes"]?.array ?? [])
    let known = rows.reduce(into: [Int64: JSONValue]()) { known, row in
      if let pid = row["pid"]?.integer { known[pid] = row }
    }
    #expect(known.keys.sorted() == [100, 102, 103, 300])
    #expect(known[100]?["memoryBytes"] == .integer(400 << 20))
    #expect(known[103]?["memoryBytes"] == .integer(0))
    for pid: Int64 in [102, 300] {
      let row = try #require(known[pid])
      #expect(row["memoryBytes"] == nil, "\(pid)")
      #expect(row["residentBytes"] == .integer(0), "\(pid)")
    }
  }

  @Test func `a person reads a dash in place of its memory`() throws {
    let reading = Self.monitor.look().observation
    let group = try #require(reading.inventory.session(owning: 100))
    let text =
      ProcessesReport(reading, includeUnattributed: true).text
      + "\n" + MineReport(takenAt: epoch, group: group).text(now: epoch)

    /// The last cell of every row about a process.
    let cells = text.split(separator: "\n").map { $0.split(separator: /\s{2,}/).map(String.init) }
    func memory(of pid: Int32) -> Set<String> {
      Set(cells.filter { $0.first == "\(pid)" }.compactMap(\.last))
    }
    #expect(memory(of: 102) == ["-"])
    #expect(memory(of: 300) == ["-"])
    #expect(memory(of: 103) == [Format.memory(0)])
    #expect(memory(of: 100) == [Format.memory(400 << 20)])
  }
}
