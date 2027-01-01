import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct OverloadGapTests {
  @Test func `the last minute includes programs measured while machine counters were missing`()
    async throws
  {
    let samples = await SamplerLoadTests().looks(
      10,
      at: { time in
        let earlier = min(time, 60)
        let later = time - earlier
        return [
          .make(
            501, path: "/opt/bin/Alpha", cpu: .seconds(3 * earlier + 0.8 * later),
            startedAfter: -3600),
          .make(
            502, path: "/opt/bin/Beta", cpu: .seconds(0.8 * earlier + 3 * later),
            startedAfter: -3600),
        ]
      },
      machine: { (30...60).contains($0) ? nil : SamplerLoadTests.counters(after: $0) })

    let overload = try #require(samples[7].overload)
    #expect(overload.heaviest.map(\.program.name) == ["Alpha", "Beta"])
    // Fifty seconds at 300 % and ten at 80 %, then another ten seconds at the lower rate.
    #expect(overload.heaviest.map { $0.usage.cpuPercent.rounded() } == [263, 117])
    #expect(samples[8].overload?.heaviest.map { $0.usage.cpuPercent.rounded() } == [227, 153])
  }

  @Test func `a missing process reading leaves its part of the minute unaccounted for`() async {
    let samples = await SamplerLoadTests().looks(
      8,
      at: { time in
        if time == 40 { return [] }
        return [.make(501, path: "/opt/bin/Alpha", cpu: .seconds(3 * time), startedAfter: -3600)]
      },
      machine: { (30...60).contains($0) ? nil : SamplerLoadTests.counters(after: $0) })

    // At 50 the process is back, but its previous total is unknown. Four intervals remain.
    #expect(samples.last?.overload?.heaviest.first?.usage.cpuPercent == 200)
  }

  @Test(arguments: [20.0, 130])
  func `a minute can span a short sleep but starts over after a long one`(sleep: Double) async {
    let times = [0.0, 10, 35, 55, 75, sleep > 120 ? 85 : 95]
    let source = ScriptedSource(
      times.map { time in
        let process = ProcessRecord.make(
          501, path: "/opt/bin/Alpha", cpu: .seconds(3 * min(time, 35)), rss: 1024,
          startedAfter: -3600)
        return Snapshot(
          takenAt: epoch + time + (time > 35 ? sleep : 0), processes: [process],
          awake: .seconds(time))
      })
    let machine = ScriptedMachine(
      times.map { time -> MachineCounters? in
        guard time != 35 && time != 55 else { return nil }
        let base = SamplerLoadTests.counters(
          after: time, pressure: sleep > 120 ? .critical : .normal)
        return MachineCounters(
          takenAt: base.takenAt + (time > 35 ? sleep : 0), startedAt: base.startedAt,
          awake: base.awake, cores: base.cores, busyTicks: base.busyTicks,
          totalTicks: base.totalTicks, disk: base.disk, memory: base.memory)
      })
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      machine: machine, store: nil, ownUser: 501)
    for _ in 0..<4 { _ = await sampler.tick() }
    let recovered = await sampler.tick()
    let next = await sampler.tick()
    if sleep > 120 {
      #expect(recovered.overload == nil)
      #expect(next.overload?.firstCause == .memory)
      #expect(next.overload?.heaviest.first?.usage.cpuPercent == 0)
      return
    }
    // The minute starts at second 15 awake. Only the next twenty seconds were busy.
    #expect(recovered.overload?.heaviest.first?.usage.cpuPercent == 100)
    #expect(next.overload?.heaviest.isEmpty == true)
  }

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
