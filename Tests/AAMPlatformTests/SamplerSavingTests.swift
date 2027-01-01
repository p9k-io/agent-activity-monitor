import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// When the app writes what it saw. It is started at the epoch and watches one Session, which
/// works all the time.
struct SamplerSavingTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  func at(_ seconds: TimeInterval) -> Date { epoch.addingTimeInterval(seconds) }

  let claude = ProcessRecord.make(100, path: "/opt/bin/claude", startedAfter: -3600)

  /// A Sampler with a look at each of these times.
  func sampler(_ times: [TimeInterval], store: Store?) -> Sampler {
    let source = ScriptedSource(
      times.map { time in
        Snapshot(
          takenAt: at(time),
          processes: [
            .make(
              100, path: "/opt/bin/claude", cpu: .seconds(time / 2), startedAfter: -3600)
          ], awake: .seconds(1000 + time))
      })
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]), store: store,
      ownUser: 501)
  }

  @Test(arguments: [3.0, 10])
  func `history is written every minute and memory every three, however often somebody looks`(
    interval: Double
  ) async throws {
    let times = Array(stride(from: 0, through: 600, by: interval))
    let sampler = sampler(times, store: try Store(url: url))
    let counter = try WriteCounter(url)

    var (history, memory): ([Double], [Double]) = ([], [])
    for time in times {
      _ = await sampler.tick()
      let written = try counter.take()
      if written["history"] != nil { history.append(time) }
      if written["meta"] != nil { memory.append(time) }
    }

    #expect(memory == [0, 180, 360, 540])
    #expect(history == Array(stride(from: 60, through: 600, by: 60)))
  }

  @Test func `what was seen since the last save is written before the app quits`() async throws {
    let sampler = sampler([0, 10, 20, 30], store: try Store(url: url))
    for _ in 0..<4 {
      _ = await sampler.tick()
    }
    #expect(try Store(url: url).usageTotals(since: epoch).isEmpty)

    await sampler.flush()

    let store = try Store(url: url)
    #expect(try store.usageTotals(since: epoch).map(\.cpuSeconds) == [15])
    #expect(try store.loadMemory().activity[claude.key]?.cpu == .seconds(15))
    #expect(try store.loadMemory().activityAsOf == at(30))
  }

  @Test func `a Sampler that has not looked yet has nothing to write`() async throws {
    let store = try Store(url: url)
    var memory = Memory.empty
    memory.lineage[claude.key] = Memory.Lineage(
      session: SessionID(harness: .claudeCode, value: "s"), project: Project(root: "/work/alpha"))
    try store.save(memory)
    let counter = try WriteCounter(url)

    await sampler([0], store: try Store(url: url)).flush()

    #expect(try counter.take() == [:])
  }

  @Test func `what only the command line tool saw is dropped once in a few hours`() async throws {
    let (hour, end) = (3600.0, 14_400.0)
    let times = Array(stride(from: 0, through: end, by: 60))
    let sampler = sampler(times, store: try Store(url: url))
    _ = await sampler.tick()
    let tool = try Store(url: url)
    var looked = try tool.loadMemory()
    looked.lineage[ProcessRecord.Key(pid: 200, startedAt: at(-60))] = Memory.Lineage(
      session: SessionID(harness: .claudeCode, value: "s-100"),
      project: Project(root: "/work/alpha"))
    try tool.save(looked, includingActivity: false, now: at(0))

    var known: [Int32: Double] = [:]
    for time in times.dropFirst() {
      _ = await sampler.tick()
      for key in try tool.loadMemory().lineage.keys { known[key.pid] = time }
    }

    let gone = try #require(known[200])
    #expect(gone > hour && gone < end)
    #expect(known[100] == end)
  }

  @Test func `a Session is forgotten thirty days after its end, in the file as well`() async throws
  {
    let day: TimeInterval = 24 * 3600
    var memory = Memory.empty
    for age in [29.0, 31] {
      memory.sessions[SessionID(harness: .claudeCode, value: "\(age) days ago")] =
        Memory.PastSession(
          project: Project(root: "/work/alpha"), title: nil, markers: [:],
          lastSeenAt: at(-age * day), endedAt: at(-age * day))
    }
    try Store(url: url).save(memory)
    let sampler = sampler([0, 10], store: try Store(url: url))

    let first = await sampler.tick().memory
    _ = await sampler.tick()
    await sampler.flush()

    let kept = try Store(url: url).loadMemory()
    #expect(Set(first.sessions.keys.map(\.value)) == ["s-100", "29.0 days ago"])
    #expect(Set(kept.sessions.keys.map(\.value)) == ["s-100", "29.0 days ago"])
  }

  @Test func `nothing a process was started with gets into the file`() async throws {
    func look(_ time: TimeInterval) -> Snapshot {
      let arguments = ["node", "/work/alpha/import-customers.js", "--token=correct-horse"]
      return Snapshot(
        takenAt: at(time),
        processes: [
          claude,
          .make(
            101, parent: 100, path: "/opt/bin/node", arguments: arguments,
            cpu: .seconds(time), startedAfter: -3600),
        ])
    }
    let store = try Store(url: url)
    let source = ScriptedSource([look(0), look(10), look(20)])
    let observer = Observer(source: source, adapters: [ClaudeLike()])
    let sampler = Sampler(source: source, observer: observer, store: store, ownUser: 501)

    _ = await sampler.tick()
    let last = (await sampler.tick(), await sampler.tick()).1
    await sampler.flush()
    _ = try CleanupRequestFiler(store: store, ownUser: 501)
      .file(pids: [101], reason: "no longer needed", in: last.observation, caller: 100)

    let bytes = try ["", "-wal"].reduce(into: Data()) { bytes, suffix in
      bytes += try Data(contentsOf: URL(fileURLWithPath: url.path + suffix))
    }
    func holds(_ text: String) -> Bool { bytes.range(of: Data(text.utf8)) != nil }
    // The process is in the file: the Session it belongs to, what it did and what is asked.
    #expect(try store.loadMemory().lineage.count == 2)
    #expect(try store.usageTotals(since: epoch).map(\.cpuSeconds) == [20])
    #expect(["/work/alpha", "s-100", "no longer needed"].allSatisfy(holds))
    #expect(["import-customers", "correct-horse"].filter(holds) == [])
  }
}
