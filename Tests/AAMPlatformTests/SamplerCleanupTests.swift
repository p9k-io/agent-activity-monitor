import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMPlatform

/// What the Cleanup rules make of the looks of the app, and that they cost nothing while they have
/// nothing to watch.
struct SamplerCleanupTests {
  /// No process ever calls the system. It notes who was asked about.
  final class Stillness: StillnessSource {
    private let keepAwake: Set<Int32>
    private let asked = Mutex<[[Int32]]>([])

    init(keepAwake: Set<Int32> = []) {
      self.keepAwake = keepAwake
    }

    /// The processes of each question.
    var questions: [[Int32]] { asked.withLock { $0 } }

    func signs(of pids: [Int32]) -> StillnessSigns? {
      asked.withLock { $0.append(pids) }
      return StillnessSigns(
        calls: Dictionary(uniqueKeysWithValues: pids.map { ($0, 7) }), keepAwake: keepAwake)
    }
  }

  static let hour: TimeInterval = 3600
  static let claude = ProcessRecord.make(100, path: "/opt/bin/claude", startedAfter: -hour)

  /// A script and what it has started. Its Session has left both behind when launchd is above it.
  static func script(below parent: Int32 = 1) -> [ProcessRecord] {
    [
      .make(
        101, parent: parent, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"],
        startedAfter: -hour, terminal: false),
      .make(102, parent: 101, path: "/opt/bin/worker", startedAfter: -hour, terminal: false),
    ]
  }

  static let rules = Sampler.Settings(
    cleanupRules: CleanupRules(enabled: [.leftovers]), canNotify: true)

  let scratch: TemporaryDirectory
  let store: Store
  let sockets = DeclaredSockets()
  let stillness = Stillness()

  init() throws {
    scratch = try TemporaryDirectory()
    store = try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
  }

  /// A Mac that is looked at once a minute. A Session is open at the first look and gone at all the
  /// others, and the script goes on.
  ///
  /// - Parameter first: The minute this run of the app begins with.
  func sampler(
    store: Store?, settings: Sampler.Settings = rules, from first: Int = 0, looks count: Int = 40
  ) -> Sampler {
    let source = ScriptedSource(
      (first...first + count).map { minute in
        Snapshot(
          takenAt: epoch.addingTimeInterval(Double(minute) * 60),
          processes: minute == 0 ? [Self.claude] + Self.script(below: 100) : Self.script())
      })
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]), sockets: sockets,
      stillness: stillness, machineRights: DeclaredMachineRights(), store: store,
      settings: settings, ownUser: 501)
  }

  /// Looks so many times.
  @discardableResult
  func look(
    _ times: Int, with sampler: Sampler, at detail: SampleDetail = []
  ) async -> [Sample] {
    var samples: [Sample] = []
    for _ in 0..<times {
      samples.append(await sampler.tick(detail))
      await sampler.settle()
    }
    return samples
  }

  // MARK: What it costs

  @Test func `nobody is asked for anything while the rules are off`() async {
    let sampler = sampler(store: store, settings: Sampler.Settings(canNotify: true))

    let samples = await look(40, with: sampler)

    #expect(samples.last?.findings.map(\.title) == ["import.mjs"])
    #expect(samples.allSatisfy { $0.cleanup == AutomaticCleanup.Judgement() })
    #expect(sockets.tables.isEmpty)
    #expect(stillness.questions.isEmpty)
  }

  @Test func `nobody is asked for anything while a rule has nothing to watch`() async {
    let source = ScriptedSource(
      (0...40).map { minute in
        Snapshot(
          takenAt: epoch.addingTimeInterval(Double(minute) * 60),
          processes: [Self.claude] + Self.script(below: 100))
      })
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]), sockets: sockets,
      stillness: stillness, store: store, settings: Self.rules, ownUser: 501)

    let samples = await look(40, with: sampler)

    #expect(samples.allSatisfy { $0.cleanup == AutomaticCleanup.Judgement() })
    #expect(sockets.tables.isEmpty)
    #expect(stillness.questions.isEmpty)
  }

  /// The look that finds something is over before anybody can ask about it.
  @Test func `whatever a rule watches is asked about at every look after the one that finds it`()
    async
  {
    let sampler = sampler(store: store)

    await look(2, with: sampler)
    #expect(sockets.tables.isEmpty)
    await look(10, with: sampler)

    #expect(sockets.tables == Array(repeating: [101, 102], count: 10))
    #expect(stillness.questions == Array(repeating: [101, 102], count: 10))
  }

  /// The look before has asked about others, and what it was told says nothing about this one.
  @Test func `a look that has not asked says that nobody can tell yet`() async {
    let sampler = sampler(store: store)
    await look(1, with: sampler, at: [.sockets])

    let samples = await look(2, with: sampler)

    let unknown: [AutomaticCleanup.Obstacle] = [.connectionsUnknown, .keepingAwakeUnknown]
    let obstacles = samples.map { $0.cleanup.held.flatMap(\.obstacles) }
    #expect(obstacles.map { $0.filter(unknown.contains) } == [unknown, []])
  }

  @Test func `a look asks once, whoever wants to know`() async {
    let sampler = sampler(store: store)

    await look(12, with: sampler, at: [.sockets, .profiles])

    #expect(sockets.tables.count == 12)
    #expect(stillness.questions == [[], []] + Array(repeating: [101, 102], count: 10))
  }

  /// Something of a Session nobody has seen, which launchd may have started just now.
  static func newcomer(_ pid: Int32, after seconds: TimeInterval) -> ProcessRecord {
    .make(
      pid, path: "/opt/bin/worker", startedAfter: seconds, terminal: false,
      markers: ["ID": "unseen"])
  }

  func sampler(
    _ looks: [(after: TimeInterval, processes: [ProcessRecord])], launchItems: ScriptedLaunchItems
  ) -> Sampler {
    let source = ScriptedSource(
      looks.map { Snapshot(takenAt: epoch.addingTimeInterval($0.after), processes: $0.processes) })
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      launchItems: launchItems, sockets: sockets, stillness: stillness, store: store,
      settings: Self.rules, ownUser: 501)
  }

  @Test func `a rule watches something new once launchd has said that it did not start it`() async {
    let worker = Self.newcomer(200, after: 5)
    let sampler = sampler(
      [(0, []), (10, [worker]), (40, [worker]), (50, [worker])],
      launchItems: ScriptedLaunchItems([
        LaunchState(readAt: epoch), LaunchState(readAt: epoch.addingTimeInterval(40)),
      ]))

    let samples = await look(4, with: sampler)

    #expect(samples.map { $0.cleanup.held.map(\.finding.title) } == [[], [], [], ["worker"]])
  }

  /// It takes longer than half of a look.
  @Test func `launchd is not asked at every look when each of them finds something new`() async {
    let launchItems = ScriptedLaunchItems((0..<20).map { _ in LaunchState(readAt: epoch) })
    let sampler = sampler(
      (0...11).map { number in
        let time = Double(number) * 10
        return (time, [Self.newcomer(200 + Int32(number), after: time - 1)])
      }, launchItems: launchItems)

    await look(12, with: sampler)

    // At the start, and every half a minute since.
    #expect(launchItems.timesAsked == 4)
  }

  // MARK: What the rules say

  /// The first look sees the Session, the second one what it has left, and the third one is the
  /// first that has asked about that.
  static let looksUntilOrder = 3 + 30

  @Test func `a rule takes what has rested for long enough, and the look says so`() async throws {
    let samples = await look(Self.looksUntilOrder, with: sampler(store: store))

    #expect(samples.dropLast().allSatisfy { $0.cleanup.order == nil })
    let last = try #require(samples.last)
    let order = try #require(last.cleanup.order)
    #expect(order.takenAt == last.takenAt)
    #expect(order.targets.map(\.pid) == [101, 102])
    #expect(order.findings.mapValues { $0.map(\.title) } == [.leftovers: ["import.mjs"]])
    #expect(last.cleanup.pause == nil)
  }

  /// What the app would not offer to a person yet a rule leaves alone as well.
  @Test func `a rule waits for as long as a person has set for something to become Stale`() async {
    var settings = Self.rules
    settings.thresholds.orphan = .seconds(45 * 60)

    let samples = await look(60, with: sampler(store: store, settings: settings, looks: 60))

    #expect(samples[40].cleanup.held.map(\.obstacles) == [[.belowThreshold(.seconds(45 * 60))]])
    // The Session has ended with the second look.
    #expect(samples.firstIndex { $0.cleanup.order != nil } == 1 + 45)
  }

  @Test func `what did not exit when it was asked to is left to a person`() async throws {
    let sampler = sampler(store: store, looks: 80)
    let order = try #require(await look(Self.looksUntilOrder, with: sampler).last?.cleanup.order)

    await sampler.didCarryOut(order, left: [order.targets[0].key])

    let samples = await look(40, with: sampler)
    #expect(samples.allSatisfy { $0.cleanup.order == nil })
    #expect(samples.last?.cleanup.held.map(\.obstacles) == [[.didNotExit]])
  }

  /// It would be asked once more after every start of the app otherwise.
  @Test func `what did not exit stays left to a person after the app was started again`()
    async throws
  {
    let earlier = sampler(store: store)
    let order = try #require(await look(Self.looksUntilOrder, with: earlier).last?.cleanup.order)
    await earlier.didCarryOut(order, left: [order.targets[0].key])
    await earlier.flush()

    let samples = await look(
      60, with: sampler(store: store, from: Self.looksUntilOrder, looks: 60))

    #expect(samples.allSatisfy { $0.cleanup.order == nil })
    #expect(samples.last?.cleanup.held.map(\.obstacles) == [[.didNotExit]])
  }

  @Test func `a rule begins to watch when a person switches it on`() async {
    let sampler = sampler(store: store, settings: Sampler.Settings(), looks: 80)
    await look(20, with: sampler)

    await sampler.update(Self.rules)

    let samples = await look(1 + Self.looksUntilOrder, with: sampler)
    // The first of them finds it, and the second one asks about it.
    #expect(samples.firstIndex { $0.cleanup.order != nil } == 1 + 30)
  }

  // MARK: What stops all of them

  @Test func `no rule ends anything while macOS shows no notifications`() async {
    var settings = Self.rules
    settings.canNotify = false

    let samples = await look(40, with: sampler(store: store, settings: settings))

    #expect(samples.allSatisfy { $0.cleanup.order == nil })
    #expect(samples.allSatisfy { $0.cleanup.pause == .notificationsOff })
  }

  /// Nobody could tell what a person has chosen to keep, nor write down what was ended.
  @Test func `no rule ends anything without a store`() async {
    let samples = await look(40, with: sampler(store: nil))

    #expect(samples.allSatisfy { $0.cleanup.order == nil })
    #expect(samples.allSatisfy { $0.cleanup.pause == .dataUnavailable })
  }

  @Test func `no rule ends anything when it cannot be read what a person keeps`() async throws {
    let sampler = sampler(store: store, looks: 80)
    await look(Self.looksUntilOrder - 1, with: sampler)
    let file = try Database(url: scratch.url.appendingPathComponent("aam.sqlite"))
    try file.execute("ALTER TABLE kept RENAME TO lost")

    let blind = await look(20, with: sampler)
    #expect(blind.allSatisfy { $0.cleanup.order == nil })
    #expect(blind.allSatisfy { $0.cleanup.pause == .dataUnavailable })

    try file.execute("ALTER TABLE lost RENAME TO kept")
    // The time has stood still meanwhile. The first look that can tell does not count either.
    let samples = await look(2, with: sampler)
    #expect(samples.map { $0.cleanup.order != nil } == [false, true])
  }

  /// It might be asked once more.
  @Test func `no rule ends anything before it could be read what did not exit earlier`()
    async throws
  {
    let sampler = sampler(store: store, looks: 80)
    let file = try Database(url: scratch.url.appendingPathComponent("aam.sqlite"))
    try file.execute("ALTER TABLE meta RENAME TO lost")

    let blind = await look(40, with: sampler)
    #expect(blind.allSatisfy { $0.cleanup.order == nil })
    #expect(blind.allSatisfy { $0.cleanup.pause == .dataUnavailable })

    try file.execute("ALTER TABLE lost RENAME TO meta")
    let samples = await look(40, with: sampler)
    #expect(samples.contains { $0.cleanup.order != nil })
  }

  // MARK: Keep

  func keep(_ processes: [ProcessRecord]) throws {
    try store.keep(processes.map { Kept(key: $0.key, name: $0.name, since: epoch) })
  }

  @Test func `whatever a person keeps is left, whole`() async throws {
    try keep([Self.script()[1]])

    let samples = await look(40, with: sampler(store: store))

    #expect(samples.allSatisfy { $0.cleanup.order == nil })
    #expect(samples.last?.facts.kept.map(\.key) == [Self.script()[1].key])
    #expect(samples.last?.cleanup.held.map(\.obstacles) == [[.kept]])
  }

  /// The app and `aam` read it from the same place.
  @Test func `the command line tool hears as well what a person keeps`() async throws {
    try keep([Self.script()[0]])
    let sampler = sampler(store: store)
    await look(20, with: sampler)
    let app = await sampler.tick([.profiles, .sockets])
    await sampler.flush()

    let source = ScriptedSource([app.observation.snapshot])
    let tool = Monitor(
      observer: Observer(source: source, adapters: [ClaudeLike()]),
      launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]), sockets: sockets,
      stillness: stillness, machineRights: DeclaredMachineRights(), store: store, ownUser: 501
    ).sample(over: 0, detail: [.profiles, .sockets])

    #expect(
      app.profiles.map(\.verdict.reason) == ["You chose to keep it.", "You chose to keep it."])
    #expect(tool.profiles.map(\.verdict) == app.profiles.map(\.verdict))
    #expect(tool.facts.kept == app.facts.kept)
  }

  /// One of the three keeps the Mac awake, and a person keeps another one.
  @Test func `a reminder counts only what can go`() async throws {
    func left(_ pid: Int32, _ name: String, below parent: Int32) -> ProcessRecord {
      .make(
        pid, parent: parent, path: "/opt/bin/\(name)", footprint: 600 << 20,
        startedAfter: -Self.hour, terminal: false)
    }
    func all(below parent: Int32) -> [ProcessRecord] {
      [left(201, "importer", below: parent), left(202, "exporter", below: parent)]
        + [left(203, "viewer", below: parent)]
    }
    try keep([all(below: 1)[1]])
    let source = ScriptedSource(
      (0...20).map { minute in
        Snapshot(
          takenAt: epoch.addingTimeInterval(Double(minute) * 60),
          processes: minute == 0 ? [Self.claude] + all(below: 100) : all(below: 1))
      })
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]), sockets: sockets,
      stillness: Stillness(keepAwake: [203]), machineRights: DeclaredMachineRights(), store: store,
      ownUser: 501)
    await look(20, with: sampler)

    let sample = await sampler.tick([.profiles, .sockets])

    #expect(Set(sample.findings.map(\.title)) == ["importer", "exporter", "viewer"])
    let canGo = try #require(sample.canGo)
    #expect(canGo.map(\.title) == ["importer"])
    #expect(CleanupReminder().title(for: canGo) == "1 thing can go")
    #expect(CleanupReminder().text(for: canGo) == "It holds 600 MB.")
  }

  @Test func `what has ended is not kept any longer, nor is whoever has its number now`()
    async throws
  {
    let worker = Self.script()[1]
    let gone = ProcessRecord.make(700, path: "/opt/bin/node")
    let before = ProcessRecord.make(101, path: "/opt/bin/node", startedAfter: -2 * Self.hour)
    try keep([worker, gone, before])

    let sample = await sampler(store: store).tick()

    #expect(sample.facts.kept.map(\.key) == [worker.key])
    // The first look of the app clears up.
    #expect(try store.kept().map(\.key) == [worker.key])
  }

  // MARK: Slow Down

  /// A person has slowed the script down, and it has let go of a daemon since.
  @Test func `what a rule ends leaves nothing slow behind`() async throws {
    let daemon = ProcessRecord.make(
      103, path: "/opt/bin/worker", startedAfter: 600, terminal: false)
    let end = Self.looksUntilOrder
    let source = ScriptedSource(
      (0...end + 5).map { minute in
        let script = minute == 0 ? [Self.claude] + Self.script(below: 100) : Self.script()
        return Snapshot(
          takenAt: epoch.addingTimeInterval(Double(minute) * 60),
          processes: (minute < end ? script : []) + (minute > 10 ? [daemon] : []))
      })
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      launchItems: ScriptedLaunchItems([
        LaunchState(readAt: epoch), LaunchState(readAt: epoch.addingTimeInterval(9 * Self.hour)),
      ]), sockets: sockets, stillness: stillness, machineRights: DeclaredMachineRights(),
      store: store, settings: Self.rules, ownUser: 501)
    let script = Self.script().map(\.key)
    let since = try #require(await look(5, with: sampler).last).takenAt
    try store.save(Slowdown(root: script[0], name: "node", members: script, since: since))

    let last = try #require(await look(end - 5, with: sampler).last)
    #expect(last.facts.slowed == Set(script))
    #expect(last.cleanup.order?.targets.map(\.key) == script)

    let sample = try #require(await look(2, with: sampler).last)
    #expect(sample.fullSpeed == [daemon.key])
    await sampler.didGiveFullSpeed(to: sample.fullSpeed, at: sample.observation.snapshot.awake)
    #expect(await look(2, with: sampler).map(\.fullSpeed) == [[], []])
    #expect(try store.slowdowns().isEmpty)
  }
}
