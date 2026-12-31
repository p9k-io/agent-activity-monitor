import AAMCore
import Foundation
import Testing

struct ApplicationMeasurementTests {
  private func viewer(
    _ cpu: Int, _ read: UInt64?, written: UInt64 = 0, started: Double = -100,
    collected: Int = 0
  ) -> ProcessRecord {
    .make(
      400, path: "/Applications/Viewer.app/Contents/MacOS/Viewer", cpu: .seconds(cpu),
      collected: .seconds(collected), disk: read.map { DiskBytes(read: $0, written: written) },
      startedAfter: started)
  }

  private func series(_ looks: [[ProcessRecord]], fresh: (Int) -> Bool = { _ in true }) throws
    -> [ApplicationTotals.Application]
  {
    var meter = UsageMeter(cores: 4)
    return try looks.enumerated().compactMap { index, processes in
      let look = Snapshot(takenAt: epoch + Double(index * 10), processes: processes)
      guard let usage = meter.measure(look, isFresh: { _ in fresh(index) }) else { return nil }
      let profiles = VerdictScene(processes: processes, usage: usage).profiler.profiles()
      return try #require(
        ApplicationTotals(profiles: profiles, inducedLoad: [], usage: usage).applications.first)
    }
  }

  @Test func `an older arrival needs a baseline while a new process starts at zero`() throws {
    let older = try series([[], [viewer(120, 600)], [viewer(120, 600)]])
    #expect(older.map(\.cpuText) == ["Unavailable", Format.cpu(0)])
    #expect(older.map(\.diskText) == ["Unavailable", Format.rate(0)])
    let born = try series([[], [viewer(3, 10_000_000, started: 4)]])
    #expect(born[0].cpuText == Format.cpu(30))
    #expect(born[0].diskText == Format.rate(1_000_000))
  }

  @Test func `a direct CPU percentage does not invent disk traffic or accept invalid CPU`() throws {
    let process = viewer(0, 0)
    let profiles = VerdictScene(processes: [process]).profiler.profiles()
    for value in [Double.nan, .infinity, -1, 0, 30] {
      let usage = Usage([process.key: value])
      let app = try #require(
        ApplicationTotals(profiles: profiles, inducedLoad: [], usage: usage).applications.first)
      #expect(app.cpuText == (value.isFinite && value >= 0 ? Format.cpu(value) : "Unavailable"))
      #expect(app.diskText == "Unavailable")
    }
  }

  @Test func `a returning disk counter supplies a baseline rather than lifetime traffic`() throws {
    let app = try series([
      [viewer(1, 200)], [viewer(2, nil)], [viewer(3, 900_000_000)],
      [viewer(4, 910_000_000)],
    ])
    #expect(app.map(\.cpuText) == Array(repeating: Format.cpu(10), count: 3))
    #expect(app.map(\.diskText) == ["Unavailable", "Unavailable", Format.rate(1_000_000)])
    #expect(app.map(\.usage.diskPerSecond) == [0, 0, 1_000_000])
    let initial = try series([[viewer(1, nil)], [viewer(2, 900_000_000)]])
    #expect(initial[0].usage.diskPerSecond == 0)
    #expect(initial[0].diskText == "Unavailable")
  }

  @Test func `regression in one counter leaves the other resource measured`() throws {
    let app = try series([
      [viewer(100, 1_000)], [viewer(0, 2_000)], [viewer(110, 3_000)],
      [viewer(111, 0, written: 100)], [viewer(112, 3_100, written: 200)],
    ])
    #expect(app[0].cpuText == "Unavailable")
    #expect(app[0].usage.readPerSecond == 100)
    #expect(app[0].diskText == Format.rate(100))
    #expect(app[1].cpuText == Format.cpu(50))
    #expect(app[1].usage.readPerSecond == 100)
    #expect(app[2].diskText == "Unavailable")
    #expect(app[2].cpuText == Format.cpu(10))
    #expect(app[2].usage.writtenPerSecond == 10)
    #expect(app[3].usage.readPerSecond <= 10)
    #expect(app[3].usage.writtenPerSecond == 10)
  }

  @Test func `a reset child counter preserves own CPU but leaves the CPU total unknown`() throws {
    let app = try series([
      [viewer(4, 0, collected: 80)], [viewer(6, 0, collected: 1)],
      [viewer(7, 0, collected: 2)],
    ])
    #expect(app[0].usage.ownPercent == 20)
    #expect(app[0].cpuText == "Unavailable")
    #expect(app[0].diskText == Format.rate(0))
    #expect(app[1].cpuText == Format.cpu(20))
  }

  @Test func `only the resource missing for a member makes the corresponding sum incomplete`()
    throws
  {
    let helper = ProcessRecord.make(
      401, parent: 400,
      path: "/Applications/Viewer.app/Contents/Helpers/draw", disk: .zero)
    let app = try series([
      [viewer(10, nil), helper], [viewer(11, 500), helper],
      [viewer(0, 600), helper],
    ])
    #expect(app[0].diskText == "Incomplete")
    #expect(app[0].cpuText == Format.cpu(10))
    #expect(app[0].members.first?.diskText == "Unavailable")
    #expect(app[1].cpuText == "Incomplete")
    #expect(app[1].members.first?.cpuText == "Unavailable")
    #expect(app[1].diskText == Format.rate(10))
  }

  @Test func `an unread process has no usage before its first pair of readings or after expiry`()
    throws
  {
    let app = try series(
      [[viewer(0, 0)], [viewer(0, 0)], [viewer(2, 20)]]
        + Array(repeating: [viewer(2, 20)], count: 31), fresh: { $0 == 0 || $0 == 2 })
    #expect(app[0].cpuText == "Unavailable")
    #expect(app[0].diskText == "Unavailable")
    #expect(app[1].cpuText == Format.cpu(10))
    #expect(app.last?.cpuText == "Unavailable")
    #expect(app.last?.diskText == "Unavailable")
  }
}
