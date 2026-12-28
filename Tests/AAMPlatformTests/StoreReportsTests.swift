import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Reports go over a month, and nobody waits for them: neither the window, which asks for the
/// requests at every look, nor the Sampler, which writes what it saw.
struct StoreReportsTests {
  let scratch: TemporaryDirectory
  let url: URL
  let store: Store

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
    store = try Store(url: url)
  }

  static let hour = DateInterval(start: epoch, duration: 3600)

  /// A minute so many minutes after the epoch, in which one program did everything.
  static func minute(_ number: Double) -> LoadMinute {
    LoadMinute(
      machine: MachineMinute(
        start: epoch.addingTimeInterval(number * 60), cpuPercent: 10, peakCPUPercent: 10,
        memoryUsed: 1000, swapUsed: 0, pressure: .normal, bytesRead: 0, bytesWritten: 0),
      programs: [
        ProgramTotal(
          program: "vite", cpuSeconds: 10, peakMemoryBytes: 1000, bytesRead: 0, bytesWritten: 0)
      ],
      macStartedAt: epoch)
  }

  /// What somebody on another thread is told. Nil when they still wait after a few seconds.
  func answer<Answer: Sendable>(
    to question: @escaping @Sendable () throws -> Answer
  ) -> Answer? {
    let (answers, isThere) = (Answers<Answer>(), DispatchSemaphore(value: 0))
    Thread.detachNewThread {
      answers.latest = try? question()
      isThere.signal()
    }
    return isThere.wait(timeout: .now() + 3) == .success ? answers.latest : nil
  }

  final class Answers<Answer: Sendable>: @unchecked Sendable {
    /// Written before the semaphore is signalled and read after.
    var latest: Answer?
  }

  // MARK: Nobody waits

  @Test func `every report is read while somebody is writing`() throws {
    try store.record([], load: [Self.minute(0)])

    // What the Sampler does with every look when the Mac is overloaded: it holds the store until
    // the disk has everything.
    try store.locked { database in
      try database.transaction(.writing) {
        try database.run("DELETE FROM program_load")
        try database.run("DELETE FROM machine_load")

        let programs = answer { [store] in try store.programReport(for: Self.hour) }
        #expect(programs?.programs.map(\.program) == ["vite"])
        let load = answer { [store] in try store.loadHistory(of: Self.hour) }
        #expect(load?.course.map(\.count) == [1])
        let usage = answer { [store] in try store.usageReport(since: epoch) }
        #expect(usage?.rows.isEmpty == true)
      }
    }
  }

  @Test func `whoever asks for the requests or writes does not wait for a report`() throws {
    try store.record([], load: [Self.minute(0)])

    try store.reading { database in
      // From here on the reader sees the file as it is now, until it is done.
      try database.rows("SELECT 1 FROM machine_load") { _ in }

      let requests = answer { [store] in try store.requests() }
      #expect(requests?.isEmpty == true)
      let isWritten = answer { [store] in
        try store.record([], load: [Self.minute(1)])
        return true
      }
      #expect(isWritten == true)
    }

    #expect(try store.loadHistory(of: Self.hour).course.map(\.count) == [2])
  }

  // MARK: What a report says

  @Test func `all of a report is from one moment`() throws {
    try store.record([], load: [Self.minute(0)])

    try store.reading { database in
      let before = try database.rows("SELECT 1 FROM machine_load") { _ in }.count
      _ = answer { [store] in try store.record([], load: [Self.minute(1)]) }
      let after = try database.rows("SELECT 1 FROM machine_load") { _ in }.count

      #expect(before == 1)
      #expect(after == 1)
    }
  }

  @Test func `a report knows what was written right before it`() throws {
    for number in 1...3 {
      try store.record([], load: [Self.minute(Double(number))])

      let report = try store.programReport(for: Self.hour)
      #expect(report.programs.map(\.cpuSeconds) == [Double(number) * 10])
    }
  }

  @Test func `nothing can be written while a report is read`() throws {
    try store.record([], load: [Self.minute(0)])

    #expect(throws: StoreError.self) {
      try store.reading { try $0.run("DELETE FROM machine_load") }
    }

    #expect(try store.loadHistory(of: Self.hour).course.count == 1)
  }

  @Test func `after a report that failed the next one can succeed`() throws {
    try store.record([], load: [Self.minute(0)])
    let elsewhere = scratch.url.appendingPathComponent("elsewhere.sqlite")

    // Nobody can open the file under its name for a while.
    try FileManager.default.moveItem(at: url, to: elsewhere)
    #expect(throws: StoreError.self) { try store.loadHistory(of: Self.hour) }
    try FileManager.default.moveItem(at: elsewhere, to: url)

    #expect(try store.loadHistory(of: Self.hour).course.count == 1)
  }
}
