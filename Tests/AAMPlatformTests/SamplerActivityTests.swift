import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Idle time from one look of the app to the next. The app is started at the epoch, and the
/// server runs since an hour before.
struct SamplerActivityTests {
  let scratch: TemporaryDirectory

  init() throws {
    scratch = try TemporaryDirectory()
  }

  /// A process with what it has used and written by then. The current user is 501 here.
  static func process(
    _ pid: Int32 = 10, cpu seconds: Double = 0, written: UInt64 = 0, user: UInt32 = 501,
    startedAfter start: TimeInterval = -3600
  ) -> ProcessRecord {
    .make(
      pid, path: "/opt/bin/server", cpu: .seconds(seconds),
      disk: DiskBytes(read: 0, written: written), user: user, startedAfter: start)
  }

  func at(_ seconds: TimeInterval) -> Date { epoch.addingTimeInterval(seconds) }

  func look(
    _ seconds: TimeInterval, awake: TimeInterval? = nil, _ processes: ProcessRecord...
  ) -> Snapshot {
    Snapshot(
      takenAt: at(seconds), processes: processes, awake: .seconds(awake ?? seconds))
  }

  /// What the app remembers after each look, from its start until it quits.
  func memories(_ looks: [Snapshot], store: Store? = nil) async -> [Memory] {
    let source = ScriptedSource(looks)
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []), store: store,
      ownUser: 501)
    var memories: [Memory] = []
    for _ in looks {
      memories.append(await sampler.tick().memory)
    }
    await sampler.flush()
    return memories
  }

  /// The Idle time of the server every half minute for four minutes, when somebody looks this
  /// often at a server that has used and written so much by then.
  func idleTimes(
    lookingEvery interval: Double, _ server: (TimeInterval) -> ProcessRecord
  ) async -> [IdleTime] {
    let times = Array(stride(from: 0, through: 240, by: interval))
    let memories = await memories(times.map { look($0, server($0)) })
    return zip(times, memories).filter { $0.0.truncatingRemainder(dividingBy: 30) == 0 }
      .map { $1.idleTime(of: Self.process().key, now: at($0)) }
  }

  // MARK: From look to look

  @Test(arguments: [3.0, 10])
  func `the same work gives the same Idle time, however often somebody looks`(interval: Double)
    async
  {
    // It hums along at 0.3 % of a core, and from second 60 to 120 it works at 5 % on top.
    let times = await idleTimes(lookingEvery: interval) { time in
      Self.process(cpu: 0.003 * time + 0.05 * min(max(0, time - 60), 60))
    }

    let (unseen, work) = (
      IdleTime.idle(since: at(0), exactly: false), IdleTime.busy(since: at(60))
    )
    let over = IdleTime.idle(since: at(120), exactly: true)
    #expect(times == [unseen, unseen, unseen, work, work, over, over, over, over])
  }

  @Test(arguments: [3.0, 10])
  func `a burst that makes 1.8 percent of ten seconds is no work`(interval: Double) async {
    // One look of three seconds that has the whole burst in it shows six percent.
    let times = await idleTimes(lookingEvery: interval) { time in
      Self.process(cpu: 0.18 * (time / 60).rounded(.down))
    }

    #expect(times == Array(repeating: .idle(since: at(0), exactly: false), count: 9))
  }

  @Test(arguments: [3.0, 10])
  func `copying is work, though it needs half a percent of a core`(interval: Double) async {
    let times = await idleTimes(lookingEvery: interval) { time in
      Self.process(cpu: 0.005 * time, written: UInt64(400_000 * time))
    }

    #expect(times.dropFirst() == ArraySlice(repeating: .busy(since: at(0)), count: 8))
  }

  @Test func `eight hours asleep reset nothing, and a person sees them as idle`() async {
    let night: TimeInterval = 8 * 3600
    let worked = Self.process(cpu: 5)
    let asleep = [
      look(0, Self.process()), look(10, worked), look(20, worked), look(24, worked),
      look(night + 25, awake: 25, worked), look(night + 35, awake: 35, worked),
    ]

    let memories = await memories(asleep)

    #expect(
      memories.suffix(2).map { $0.idleTime(of: worked.key, now: at(night + 35)) }
        == Array(repeating: .idle(since: at(10), exactly: true), count: 2))
  }

  // MARK: Who is watched

  @Test func `right after the start nothing is working, however hard it works`() async throws {
    let young = Self.process(20, cpu: 0.5, startedAfter: -1)

    let memory = try #require(await memories([look(0, Self.process(cpu: 900), young)]).first)

    #expect(
      [Self.process().key, young.key].map { memory.idleTime(of: $0, now: at(0)) }
        == Array(repeating: .idle(since: at(0), exactly: false), count: 2))
  }

  @Test func `a new process is known from the first look that sees it`() async {
    let new = Self.process(20, startedAfter: 1)

    let memories = await memories([look(0, Self.process()), look(3, Self.process(), new)])

    #expect(memories[1].idleTime(of: new.key, now: at(3)) == .busy(since: nil))
  }

  @Test func `all processes of the user are watched, though they belong to no Session`() async {
    let looks = [0.0, 10].map { look($0, Self.process(), Self.process(20, user: 0)) }

    let memories = await memories(looks)

    #expect(memories.map { Set($0.activity.keys) } == [[Self.process().key], [Self.process().key]])
  }

  @Test func `the memory of a server that keeps growing is told from what it had settled at`()
    async
  {
    func server(gigabytes: UInt64) -> ProcessRecord {
      .make(10, path: "/opt/bin/node", footprint: gigabytes << 30)
    }

    // It started at the epoch.
    let memories = await memories([
      look(0, server(gigabytes: 1)), look(300, server(gigabytes: 2)),
      look(600, server(gigabytes: 3)), look(9000, server(gigabytes: 17)),
    ])

    #expect(
      memories.map { $0.growth(of: server(gigabytes: 17)) }
        == [nil, nil]
        + Array(repeating: MemoryGrowth(from: 3 << 30, to: 17 << 30, since: at(600)), count: 2))
  }

  // MARK: From one start of the app to the next

  /// The store in the scratch directory, opened anew.
  func store() throws -> Store {
    try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
  }

  @Test func `what a process did while the app was off is told when it starts again`() async throws
  {
    let (worked, other) = (Self.process(cpu: 5), Self.process(20))
    _ = await memories(
      [look(0, Self.process(), other), look(10, worked, other), look(20, worked, other)],
      store: try store())

    let computed = Self.process(20, cpu: 300)
    let next = await memories(
      [look(4000, worked, computed), look(4010, worked, computed)], store: try store())

    #expect(
      next.map { $0.idleTime(of: worked.key, now: at(4010)) }
        == Array(repeating: .idle(since: at(10), exactly: true), count: 2))
    #expect(
      next.map { $0.idleTime(of: computed.key, now: at(4010)) }
        == Array(repeating: .idle(since: at(4000), exactly: false), count: 2))
  }

  @Test func `growth is told from what a server had settled at, though the app started anew`()
    async throws
  {
    func server(gigabytes: UInt64) -> ProcessRecord {
      .make(10, path: "/opt/bin/node", footprint: gigabytes << 30)
    }
    _ = await memories(
      [look(300, server(gigabytes: 1)), look(600, server(gigabytes: 3))], store: try store())

    let next = await memories([look(9000, server(gigabytes: 17))], store: try store())

    #expect(
      next.first?.growth(of: server(gigabytes: 17))
        == MemoryGrowth(from: 3 << 30, to: 17 << 30, since: at(600)))
  }
}
