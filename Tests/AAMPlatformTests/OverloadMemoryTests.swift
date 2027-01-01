import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

private func at(_ seconds: Double) -> Date { epoch.addingTimeInterval(seconds) }

/// What a person hears about overloads over several runs of the app, with nothing but the store
/// between them.
///
/// The first look of a run has nothing to compare with. The second one finds that memory is short,
/// and a minute later that is an overload.
struct OverloadMemoryTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  /// One run of the app: it takes a look every twenty seconds and does with it what the model of the
  /// app does.
  ///
  /// - Parameters:
  ///   - isOn: Whether a person has switched on that they want to be told.
  ///   - isShort: Whether memory is short, so many seconds after the epoch.
  /// - Returns: When a person was told about an overload.
  private func run(
    from start: Double, to end: Double, store: Store?, isOn: Bool = true,
    isShort: (Double) -> Bool = { _ in true }
  ) async -> [Double] {
    let times = Array(stride(from: start, through: end, by: 20))
    let sampler = Self.sampler(at: times, store: store, isShort: isShort)
    var alerts = LoadAlerts(after: .seconds(900))
    if let memory = try? store?.overloadMemory() {
      alerts.goOn(with: memory, lastSeen: try? store?.lastOverload())
    }
    var told: [Double] = []
    for time in times {
      let sample = await sampler.tick()
      let known = alerts.overloads
      if alerts.due(sample.overload, now: sample.takenAt, reading: sample.machine, isOn: isOn)
        != nil
      {
        told.append(time)
      }
      if alerts.overloads != known { try? store?.save(alerts.overloads) }
    }
    return told
  }

  private static func sampler(
    at times: [Double], store: Store?, isShort: (Double) -> Bool
  ) -> Sampler {
    let source = ScriptedSource(
      times.map {
        Snapshot(
          takenAt: at($0), processes: SamplerLoadTests.processes(after: 5000 + $0),
          awake: .seconds(5000 + $0))
      })
    let counters = times.map { time in
      let busy = SamplerLoadTests.counters(
        after: 5000 + time, pressure: isShort(time) ? .warning : .normal)
      // The CPU has little to do, so only the memory decides.
      return MachineCounters(
        takenAt: at(time), startedAt: busy.startedAt, awake: busy.awake, cores: busy.cores,
        busyTicks: UInt64((5000 + time) * 40), totalTicks: busy.totalTicks, disk: busy.disk,
        memory: busy.memory)
    }
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      machine: ScriptedMachine(counters), store: store, ownUser: 501)
  }

  // MARK: One overload

  @Test(arguments: [MemoryPressure.warning, .critical])
  func `missing counters before the first measurement do not end an overload`(
    pressure: MemoryPressure
  ) async throws {
    let store = try Store(url: url)
    _ = await run(from: 0, to: 1900, store: store)
    let times = [1905.0, 1906, 1909, 1916, 1927, 1954, 1976, 1990]
    let source = ScriptedSource(times.map { Snapshot(takenAt: at($0), processes: []) })
    let readings: [MachineCounters?] = times.map { time in
      if time == 1906 || time == 1909 { return nil }
      let counters = SamplerLoadTests.counters(after: time, pressure: pressure)
      return MachineCounters(
        takenAt: at(time + 0.125), startedAt: counters.startedAt, awake: counters.awake,
        cores: 4, busyTicks: UInt64(time * 40), totalTicks: counters.totalTicks,
        disk: counters.disk, memory: counters.memory)
    }
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      machine: ScriptedMachine(readings), store: store, ownUser: 501)
    var alerts = LoadAlerts(after: .seconds(900))
    alerts.goOn(with: try store.overloadMemory(), lastSeen: try store.lastOverload())
    for _ in times {
      let sample = await sampler.tick()
      let now = sample.machine?.takenAt ?? sample.takenAt
      #expect(alerts.due(sample.overload, now: now, reading: sample.machine) == nil)
    }
    #expect(alerts.overloads == OverloadMemory(toldAt: at(80), known: at(1916.125)))
  }

  /// By then the half hour is over as well, so nothing but knowing the overload again keeps the
  /// second run quiet.
  @Test(arguments: [(0.0, true), (119, true), (121, false)])
  func `an overload is told about once, also when the app was started again meanwhile`(
    gap: Double, isSame: Bool
  ) async throws {
    let first = await run(from: 0, to: 1900, store: try Store(url: url))
    let second = await run(from: 1900 + gap, to: 2200 + gap, store: try Store(url: url))

    #expect(first == [80])
    #expect(second == (isSame ? [] : [1980 + gap]))
  }

  @Test func `it is known again when the app was started again twice`() async throws {
    _ = await run(from: 0, to: 1900, store: try Store(url: url))

    #expect(await run(from: 1905, to: 2205, store: try Store(url: url)).isEmpty)
    #expect(await run(from: 2210, to: 2510, store: try Store(url: url)).isEmpty)
  }

  @Test func `one that began after the restart is another one`() async throws {
    _ = await run(from: 0, to: 1900, store: try Store(url: url))

    let second = await run(from: 1905, to: 2600, store: try Store(url: url)) { $0 > 2200 }

    #expect(second == [2265])
  }

  @Test func `an observed end survives a quick restart and keeps the time of the alert`()
    async throws
  {
    let store = try Store(url: url)
    let first = await run(from: 0, to: 1960, store: store) { $0 < 1900 }
    #expect(first == [80])
    let next = try Store(url: url)
    #expect(try next.overloadMemory() == OverloadMemory(toldAt: at(80)))
    #expect(await run(from: 1965, to: 2105, store: next) == [2045])
  }

  @Test(arguments: [true, false])
  func `a decision refused once reaches the next run with the next history write`(isOn: Bool)
    async throws
  {
    let store = try Store(url: url)
    try store.locked { try $0.execute("PRAGMA busy_timeout = 0") }
    let blocker = try Database(url: url)
    let sampler = Self.sampler(at: [0, 20, 40, 60, 80, 100, 120], store: store) { _ in true }
    var alerts = LoadAlerts(after: .seconds(900))
    for _ in 0..<5 {
      let sample = await sampler.tick()
      _ = alerts.due(sample.overload, now: sample.takenAt, reading: sample.machine, isOn: isOn)
    }
    let expected = OverloadMemory(toldAt: isOn ? at(80) : nil, known: at(20))
    #expect(alerts.overloads == expected)
    try blocker.execute("BEGIN IMMEDIATE")
    #expect(throws: StoreError.self) { try store.save(alerts.overloads) }
    try blocker.execute("ROLLBACK")
    _ = await sampler.tick()
    let next = try Store(url: url)
    #expect(try next.overloadMemory() == expected)
    let counter = try WriteCounter(url)
    _ = await sampler.tick()
    #expect(try counter.take()["meta"] == 1)
    #expect(await run(from: 125, to: 2105, store: next).isEmpty)
  }

  @Test func `a refused decision cannot replace a later end or write again on quiet looks`()
    async throws
  {
    let store = try Store(url: url)
    let db = try Database(url: url)
    try db.execute(
      """
      CREATE TABLE decisions (value TEXT);
      CREATE TRIGGER count_decisions AFTER INSERT ON meta WHEN NEW.key = 'overload_memory'
      BEGIN INSERT INTO decisions VALUES (NEW.value); END;
      CREATE TRIGGER count_changes AFTER UPDATE ON meta WHEN NEW.key = 'overload_memory'
      BEGIN INSERT INTO decisions VALUES (NEW.value); END;
      """)
    try store.locked { try $0.execute("PRAGMA query_only = 1") }
    #expect(throws: StoreError.self) {
      try store.save(OverloadMemory(toldAt: at(80), known: at(20)))
    }
    try store.locked { try $0.execute("PRAGMA query_only = 0") }
    let ended = OverloadMemory(toldAt: at(80))
    try store.save(ended)
    _ = await run(from: 180, to: 480, store: store) { _ in false }
    #expect(try Store(url: url).overloadMemory() == ended)
    #expect(try db.rows("SELECT value FROM decisions") { $0.text(0) }.count == 1)
  }

  // MARK: The half hour

  /// The first one was over long before the app was started again.
  @Test(arguments: [(300.0, 1880.0), (1799, 1899), (1805, 1885)])
  func `a restart does not shorten the half hour between two notifications`(
    start: Double, told: Double
  ) async throws {
    let first = await run(from: 0, to: 200, store: try Store(url: url)) { $0 < 120 }
    let second = await run(from: start, to: 2400, store: try Store(url: url))

    #expect(first == [80])
    #expect(second == [told])
  }

  @Test func `a clock that was set back meanwhile silences nothing`() async throws {
    _ = await run(from: 0, to: 1900, store: try Store(url: url))

    #expect(await run(from: -3600, to: -3400, store: try Store(url: url)) == [-3520])
  }

  // MARK: Nobody was told

  @Test func `one nobody was told about is not told about later, and keeps no other one quiet`()
    async throws
  {
    let first = await run(from: 0, to: 300, store: try Store(url: url), isOn: false)
    let same = await run(from: 305, to: 505, store: try Store(url: url))
    let another = await run(from: 705, to: 905, store: try Store(url: url))

    #expect(first.isEmpty)
    #expect(same.isEmpty)
    #expect(another == [785])
  }

  // MARK: The store

  @Test func `without a store every run tells about it`() async {
    #expect(await run(from: 0, to: 200, store: nil) == [80])
    #expect(await run(from: 205, to: 405, store: nil) == [285])
  }

  @Test func `a store that cannot be written keeps nobody quiet and changes nothing else`()
    async throws
  {
    func store() throws -> Store {
      let store = try Store(url: url)
      try store.locked { try $0.execute("PRAGMA query_only = 1") }
      #expect(throws: StoreError.self) { try store.save(OverloadMemory(toldAt: epoch)) }
      return store
    }

    #expect(await run(from: 0, to: 300, store: try store()) == [80])
    #expect(await run(from: 305, to: 605, store: try store()) == [385])
  }

  @Test func `nothing is known of a run before the first one, or when it cannot be read`() throws {
    let store = try Store(url: url)
    #expect(try store.overloadMemory() == OverloadMemory())
    #expect(try store.lastOverload() == nil)

    try store.save(OverloadMemory(toldAt: epoch, known: epoch))
    try Database(url: url).execute("UPDATE meta SET value = 'x' WHERE key LIKE 'overload%'")

    #expect(try store.overloadMemory() == OverloadMemory())
  }

  /// An overload is known by the very moment it began.
  @Test func `every moment reads back as exactly the same`() throws {
    let moments = [0.1, 1 / 3.0, 802_526_461.123456789].map(
      Date.init(timeIntervalSinceReferenceDate:))
    for moment in moments {
      let store = try Store(url: url)
      let memory = OverloadMemory(toldAt: moment + 70, known: moment)
      let seen = SeenOverload(beganAt: moment, seenAt: moment + 0.7)
      try store.save(memory)
      try store.record([], load: [StoreReportsTests.minute(0)], overload: seen)

      let next = try Store(url: url)
      #expect(try next.overloadMemory() == memory)
      #expect(try next.lastOverload() == seen)
    }
  }

  // MARK: When it is written

  /// Each write takes the disk its time, and a Mac that is overloaded has none to give away.
  @Test func `the last look at an overload is written with the minute it lies in`() async throws {
    let store = try Store(url: url)
    let times = Array(stride(from: 0.0, through: 170, by: 10))
    let sampler = Self.sampler(at: times, store: store) { $0 < 125 }
    let counter = try WriteCounter(url)
    var (seen, minutes): ([Double], [Double]) = ([], [])
    for time in times {
      let sample = await sampler.tick()
      let written = try counter.take()
      if written["machine_load"] != nil { minutes.append(time) }
      guard sample.overload != nil else { continue }
      #expect(written["meta"] == 1, "\(time)")
      let last = try store.lastOverload()
      #expect(last?.beganAt == at(10))
      if let last { seen.append(last.seenAt.timeIntervalSince(epoch)) }
    }

    // Memory is short from second 10 to second 120. That is an overload from second 70 on, until it
    // has not been short for a minute.
    #expect(seen == Array(stride(from: 70, through: 170, by: 10)))
    #expect(Set(seen).isSubset(of: minutes))
  }

  @Test func `it is written with the minute, or neither of them is`() throws {
    let store = try Store(url: url)
    try Database(url: url).execute(
      """
      CREATE TRIGGER broken BEFORE INSERT ON machine_load
      BEGIN SELECT RAISE(ABORT, 'not now'); END
      """)

    #expect(throws: StoreError.self) {
      try store.record(
        [], load: [StoreReportsTests.minute(0)],
        overload: SeenOverload(beganAt: epoch, seenAt: epoch + 70))
    }

    #expect(try store.lastOverload() == nil)
  }
}
