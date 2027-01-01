import AAMCore
import Foundation
import Testing

@testable import AAMPlatform
@testable import aam

struct SamplerGrowthTests {
  private func look(_ t: Double, _ gb: UInt64, started: Double = -590, other: UInt64 = 1)
    -> Snapshot
  {
    Snapshot(
      takenAt: epoch.addingTimeInterval(t),
      processes: [
        .make(
          200, path: "/opt/bin/example", cpu: .seconds(t), footprint: gb << 30,
          disk: .zero, startedAfter: started),
        .make(
          201, path: "/opt/bin/example", footprint: other << 30, disk: .zero, startedAfter: -590),
      ])
  }

  @Test(arguments: [false, true])
  func `why sees growth before the next save and only the growing process is written`(
    profiles: Bool
  ) async throws {
    let scratch = try TemporaryDirectory()
    let url = scratch.url.appending(path: "example.sqlite")
    let store = try Store(url: url)
    let source = ScriptedSource([
      look(0, 1), look(10, 1), look(20, 2), look(30, 3), look(40, 4), look(180, 4),
    ])
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []),
      store: store, ownUser: 501)
    let detail: SampleDetail = profiles ? .profiles : []
    _ = await sampler.tick(detail)
    let writes = try WriteCounter(url)
    _ = await sampler.tick(detail)
    _ = await sampler.tick(detail)
    #expect(try writes.take().isEmpty)
    let sample = await sampler.tick(detail)
    #expect(sample.groups.first?.growth?.memory.from == 1 << 30)
    if profiles {
      #expect(sample.profiles.first(where: { $0.growth != nil })?.growth?.to == 3 << 30)
    }
    #expect(try writes.take() == ["activity": 1])
    let saved = try Store(url: url).loadMemory()
    let key = look(0, 1).processes[0].key
    #expect(saved.activity[key]?.cpu == .zero)
    #expect(saved.activity[key]?.settled?.at == epoch.addingTimeInterval(10))
    #expect(saved.activityAsOf == epoch)
    func why(_ snapshot: Snapshot) throws -> String {
      let monitor = Monitor(
        observer: Observer(source: ScriptedSource([snapshot]), adapters: []),
        signatures: DeclaredSignatures(), store: try Store(url: url), ownUser: 501)
      return try #require(WhyReport(pid: 200, in: monitor, over: 0)).text
    }
    #expect(try why(look(31, 3)).contains("up from 1 GB"))
    #expect(try !why(look(31, 4, started: 30)).contains("up from"))
    _ = await sampler.tick(detail)
    #expect(try writes.take().isEmpty)
    _ = await sampler.tick(detail)
    #expect(try Store(url: url).loadMemory().activityAsOf == epoch.addingTimeInterval(180))
  }

  @Test(arguments: [false, true])
  func `why sees growth after the first save failed even across a restart of the Mac`(
    previousBoot: Bool
  ) async throws {
    let scratch = try TemporaryDirectory()
    let url = scratch.url.appending(path: "example.sqlite")
    let store = try Store(url: url)
    let first = look(0, 2, started: -700)
    let grown = look(10, 4, started: -700)
    if previousBoot {
      var old = Memory.empty
      old.activityAsOf = epoch.addingTimeInterval(-1000)
      // By the time the write succeeds the Mac has been awake longer than this again.
      old.activityAwake = first.awake + .seconds(5)
      old.activity[look(0, 1, started: -2000).processes[0].key] =
        Memory.Activity(lastBusyAt: epoch.addingTimeInterval(-1000), isExact: true)
      try store.save(old, now: epoch)
    }
    let source = ScriptedSource([first, grown, look(20, 4, started: -700)])
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []),
      store: store, ownUser: 501)
    try store.locked { try $0.execute("PRAGMA query_only = 1") }
    _ = await sampler.tick()
    try store.locked { try $0.execute("PRAGMA query_only = 0") }
    let writes = try WriteCounter(url)
    _ = await sampler.tick()
    let saved = try Store(url: url).loadMemory()
    #expect(saved.activityAsOf == grown.takenAt)
    #expect(saved.activityAwake == grown.awake)
    #expect(saved.activity.count == 1)
    #expect(saved.activity[grown.processes[0].key]?.cpu == .seconds(10))
    let monitor = Monitor(
      observer: Observer(source: ScriptedSource([grown]), adapters: []),
      signatures: DeclaredSignatures(), store: try Store(url: url), ownUser: 501)
    let report = try #require(WhyReport(pid: 200, in: monitor, over: 0))
    #expect(report.text.contains("4 GB, up from 2 GB 10s ago"))
    #expect(try writes.take() == ["activity": previousBoot ? 2 : 1, "meta": 2])
    _ = await sampler.tick()
    #expect(try writes.take().isEmpty)
  }

  @Test func `a refused first save leaves a usable clock and unrelated totals together`()
    async throws
  {
    let scratch = try TemporaryDirectory()
    let url = scratch.url.appending(path: "example.sqlite")
    let store = try Store(url: url)
    let first = look(0, 2, started: -700)
    let other = first.processes[1].key
    var earlier = Memory.empty
    earlier.activityAsOf = epoch.addingTimeInterval(-30)
    earlier.activityAwake = first.awake - .seconds(30)
    earlier.activity[other] = Memory.Activity(
      lastBusyAt: epoch.addingTimeInterval(-60), isExact: true)
    try store.save(earlier, now: epoch)
    let grown = look(10, 4, started: -700)
    let source = ScriptedSource([first, grown])
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []),
      store: store, ownUser: 501)
    try store.locked { try $0.execute("PRAGMA query_only = 1") }
    _ = await sampler.tick()
    try store.locked { try $0.execute("PRAGMA query_only = 0") }
    let writes = try WriteCounter(url)
    _ = await sampler.tick()
    #expect(try writes.take() == ["activity": 1])
    var saved = try Store(url: url).loadMemory()
    #expect(saved.activityAsOf == earlier.activityAsOf)
    #expect(saved.activityAwake == earlier.activityAwake)
    #expect(saved.activity[other] == earlier.activity[other])
    saved.catchUp(with: grown)
    #expect(saved.growth(of: grown.processes[0])?.since == epoch)
  }

  @Test func `a newly seen process gets its settled memory after a refused write`() async throws {
    let scratch = try TemporaryDirectory()
    let url = scratch.url.appending(path: "example.sqlite")
    let store = try Store(url: url)
    let source = ScriptedSource([
      Snapshot.of(), look(10, 1), look(20, 4, other: 3), look(30, 4, other: 3),
      look(40, 4, other: 3),
    ])
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []),
      store: store, ownUser: 501)
    _ = await sampler.tick()
    let writes = try WriteCounter(url)
    _ = await sampler.tick()
    try store.locked { try $0.execute("PRAGMA query_only = 1") }
    _ = await sampler.tick()
    #expect(try writes.take().isEmpty)
    try store.locked { try $0.execute("PRAGMA query_only = 0") }
    _ = await sampler.tick()
    #expect(try writes.take() == ["activity": 2])
    let saved = try Store(url: url).loadMemory()
    for process in look(30, 4, other: 3).processes {
      #expect(saved.growth(of: process)?.from == 1 << 30)
    }
    _ = await sampler.tick()
    #expect(try writes.take().isEmpty)
  }
}
