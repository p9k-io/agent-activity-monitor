import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct OverloadGapTests {
  /// The machine counters arrive an eighth of a second after the process snapshot.
  private func sampler(_ times: [Double], missing: Set<Double> = [], store: Store? = nil) -> Sampler
  {
    let source = ScriptedSource(
      times.map { Snapshot(takenAt: epoch + $0, processes: [], awake: .seconds($0)) })
    let counters = times.map {
      missing.contains($0) ? nil : SamplerLoadTests.counters(after: $0 + 0.125, pressure: .critical)
    }
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      machine: ScriptedMachine(counters), store: store, ownUser: 501)
  }

  @Test(arguments: [119.0, 120, 121])
  func `when the half hour ends only a measurement can trigger an alert`(gap: Double) async {
    var alerts = LoadAlerts(after: .seconds(900))
    alerts.goOn(with: OverloadMemory(toldAt: epoch + 70), lastSeen: nil)
    let times = [1750.0, 1760, 1870, 1760 + gap, 1770 + gap]
    let sampler = sampler(times, missing: [1870])
    var told: [Date] = []
    for time in times {
      let sample = await sampler.tick()
      let now = sample.machine?.takenAt ?? sample.takenAt
      if let overload = alerts.due(sample.overload, now: now, reading: sample.machine) {
        told.append(now)
        #expect(overload.beganAt == epoch + (gap > 120 ? 1881.125 : 1760.125))
      }
      if time == 1870 { #expect(alerts.overloads == OverloadMemory(toldAt: epoch + 70)) }
    }
    #expect(told == [epoch + (gap > 120 ? 1891.125 : 1760.125 + gap)])
  }

  @Test(arguments: [119.0, 120, 121, 135])
  func `a restart goes by the last measurement even after many missing looks`(gap: Double)
    async throws
  {
    let scratch = try TemporaryDirectory()
    let url = scratch.url.appendingPathComponent("trial.sqlite")
    let store = try Store(url: url)
    let missing = Array(stride(from: 2010.0, to: 2000 + gap, by: 10))
    let measured = [60.0] + Array(stride(from: 70.0, through: 1990, by: 120)) + [2000]
    let sampler = sampler(measured + missing, missing: Set(missing), store: store)
    var alerts = LoadAlerts(after: .seconds(900))
    for _ in measured {
      let sample = await sampler.tick()
      let now = sample.machine?.takenAt ?? sample.takenAt
      if alerts.due(sample.overload, now: now, reading: sample.machine) != nil {
        try store.save(alerts.overloads)
      }
    }
    let memory = OverloadMemory(toldAt: epoch + 70.125, known: epoch + 70.125)
    for time in missing {
      let sample = await sampler.tick()
      #expect((sample.overload != nil) == (time <= 2120))
      #expect(alerts.due(sample.overload, now: sample.takenAt, reading: sample.machine) == nil)
      #expect(alerts.overloads == memory)
    }
    let next = try Store(url: url)
    let last = try next.lastOverload()
    #expect(last == SeenOverload(beganAt: epoch + 70.125, seenAt: epoch + 2000.125))
    var resumed = LoadAlerts(after: .seconds(900))
    resumed.goOn(with: try next.overloadMemory(), lastSeen: last)
    let start = 2000.125 + gap
    let again = self.sampler([start, start + 10])
    let initial = await again.tick()
    _ = resumed.due(nil, now: initial.takenAt, reading: initial.machine)
    let sample = await again.tick()
    let reading = try #require(sample.machine)
    let due = resumed.due(sample.overload, now: reading.takenAt, reading: reading)
    #expect((due != nil) == (gap > 120))
  }

  @Test func `retrying a refused minute during a gap saves the original measurement and decision`()
    async throws
  {
    let scratch = try TemporaryDirectory()
    let url = scratch.url.appendingPathComponent("trial.sqlite")
    let store = try Store(url: url)
    let sampler = sampler([60, 70, 80, 120], missing: [80, 120], store: store)
    _ = await sampler.tick()
    try store.locked { try $0.execute("PRAGMA query_only = 1") }
    let sample = await sampler.tick()
    let memory = OverloadMemory(toldAt: epoch + 70.125, known: sample.overload?.beganAt)
    #expect(throws: StoreError.self) { try store.save(memory) }
    #expect(try store.lastOverload() == nil)
    try store.locked { try $0.execute("PRAGMA query_only = 0") }
    _ = await sampler.tick()
    _ = await sampler.tick()
    let next = try Store(url: url)
    #expect(
      try next.lastOverload() == SeenOverload(beganAt: epoch + 70.125, seenAt: epoch + 70.125))
    #expect(try next.overloadMemory() == memory)
  }

  @Test func `missing measurements do not force urgent writes after six refusals`() async throws {
    let scratch = try TemporaryDirectory()
    let store = try Store(url: scratch.url.appendingPathComponent("trial.sqlite"))
    let missing = [80.0, 90, 100, 110, 120, 130, 180]
    let sampler = sampler([60, 70] + missing, missing: Set(missing), store: store)
    _ = await sampler.tick()
    try store.locked { try $0.execute("PRAGMA query_only = 1") }
    for _ in 0..<6 { _ = await sampler.tick() }
    try store.locked { try $0.execute("PRAGMA query_only = 0") }
    _ = await sampler.tick()
    #expect(try store.lastOverload() == nil)
    _ = await sampler.tick()
    #expect(try store.lastOverload()?.seenAt == epoch + 70.125)
  }
}
