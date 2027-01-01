import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// How the looks of the app follow what a person has slowed down, and what the command line tool
/// makes of the same records.
struct SamplerSlowdownTests {
  /// Every process of this name is a service that does the work of other Sessions.
  struct EngineLike: HarnessAdapter {
    let harness = HarnessID.openCode
    let markerNames: Set<String> = []

    func sessions(in snapshot: Snapshot) -> [Session] { [] }

    func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
      HarnessReading(
        engines: snapshot.processes.filter { $0.name == "opencode" }.map {
          Engine(root: $0.key, harness: harness, comesBack: true)
        })
    }
  }

  static let shell = ProcessRecord.make(90, path: "/bin/zsh", startedAfter: -60)
  static let build = ProcessRecord.make(
    100, parent: 90, path: "/opt/bin/gradle", startedAfter: -60)
  static let worker = started(101, below: 100, after: 5)
  static let launchd = LaunchState(readAt: epoch.addingTimeInterval(1_000_000))

  static func started(
    _ pid: Int32, below parent: Int32 = 1, path: String = "/opt/bin/worker",
    after seconds: TimeInterval
  ) -> ProcessRecord {
    .make(pid, parent: parent, path: path, startedAfter: seconds)
  }

  let scratch: TemporaryDirectory
  let url: URL
  let store: Store

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
    store = try Store(url: url)
  }

  /// An app that finds these processes at its looks, ten seconds apart. The last ones run on.
  ///
  /// - Parameter answers: What launchd says each time it is asked. Then it says nothing any more.
  func sampler(
    _ looks: [ProcessRecord]..., from start: TimeInterval = 0, store: Store?,
    launchd answers: [LaunchState] = [launchd]
  ) -> Sampler {
    let source = ScriptedSource(
      (0..<looks.count + 9).map { number in
        let time = start + Double(number) * 10
        return Snapshot(
          takenAt: epoch.addingTimeInterval(time), processes: looks[min(number, looks.count - 1)],
          awake: .seconds(time))
      })
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [EngineLike()]),
      launchItems: ScriptedLaunchItems(answers), store: store, ownUser: 501)
  }

  /// A person slows something down that the first look has found, and that is written down.
  func slowDown(_ processes: ProcessRecord...) throws {
    try store.save(
      Slowdown(
        root: processes[0].key, name: "gradle", members: processes.map(\.key), since: epoch))
  }

  func members() throws -> [Int32]? { try store.slowdowns().first?.members.map(\.pid) }

  /// The app looks, gives full speed to whoever the look names, and says so half a second later.
  @discardableResult
  func look(with sampler: Sampler) async -> Sample {
    let sample = await sampler.tick()
    await sampler.didGiveFullSpeed(
      to: sample.fullSpeed, at: sample.observation.snapshot.awake + .milliseconds(500))
    await sampler.settle()
    return sample
  }

  // MARK: While it goes on

  @Test func `whatever is started below a member is shown as slow and written down`() async throws {
    let sampler = sampler(
      [Self.shell, Self.build], [Self.shell, Self.build, Self.worker], store: store)
    #expect(await look(with: sampler).facts.slowed.isEmpty)
    try slowDown(Self.build)

    let sample = await look(with: sampler)

    #expect(sample.facts.slowed == [Self.build.key, Self.worker.key])
    #expect(sample.fullSpeed.isEmpty)
    #expect(try members() == [100, 101])
    #expect(await !sampler.isEndingSlowdown)
  }

  /// It does the work of other Sessions as well.
  @Test func `an engine a member has started is to go back right after the look`() async throws {
    let engine = Self.started(102, below: 100, path: "/opt/bin/opencode", after: 6)
    let sampler = sampler([Self.build], [Self.build, engine], [Self.build, engine], store: store)
    await look(with: sampler)
    try slowDown(Self.build)

    let samples = [await look(with: sampler), await look(with: sampler)]

    #expect(samples.map(\.fullSpeed) == [[engine.key], []])
    #expect(samples.map(\.facts.slowed) == [[Self.build.key], [Self.build.key]])
    #expect(try members() == [100])
  }

  /// Most of the time nothing is slowed down, or nothing about it changes.
  @Test func `a look writes nothing when nothing has changed`() async throws {
    let sampler = sampler([Self.shell, Self.build], store: store)
    await look(with: sampler)
    try slowDown(Self.build)
    await look(with: sampler)
    let reader = try Database(url: url, access: .readOnly)
    let version = { try reader.rows("PRAGMA data_version") { $0.integer(0) } }
    let before = try version()

    #expect(await look(with: sampler).facts.slowed == [Self.build.key])

    #expect(try version() == before)
  }

  // MARK: The end

  /// Nobody has seen the daemon with whoever has started it.
  @Test func `what the last member has left behind goes back, and then the record goes`()
    async throws
  {
    let daemon = Self.started(103, after: 14)
    let sampler = sampler(
      [Self.build], [Self.build, Self.worker], [daemon], [daemon], store: store)
    await look(with: sampler)
    try slowDown(Self.build)
    await look(with: sampler)

    let sample = await look(with: sampler)
    #expect(sample.fullSpeed == [daemon.key])
    #expect(sample.facts.slowed.isEmpty)
    #expect(try store.slowdowns().count == 1)
    #expect(await sampler.isEndingSlowdown)

    // Twice nobody is found any more.
    #expect(await look(with: sampler).fullSpeed.isEmpty)
    #expect(try store.slowdowns().count == 1)
    #expect(await sampler.isEndingSlowdown)
    #expect(await look(with: sampler).fullSpeed.isEmpty)
    #expect(try store.slowdowns().isEmpty)
    #expect(await !sampler.isEndingSlowdown)
  }

  @Test func `a person who asks for full speed gets it for everything below as well`() async throws
  {
    let sampler = sampler(
      [Self.shell, Self.build], [Self.shell, Self.build, Self.worker], store: store)
    await look(with: sampler)
    try slowDown(Self.build)
    await look(with: sampler)

    await sampler.endSlowdowns(of: [Self.worker.key])
    let sample = await look(with: sampler)

    #expect(sample.fullSpeed == [Self.build.key, Self.worker.key])
    #expect(sample.facts.slowed.isEmpty)
    for _ in 0..<2 { await look(with: sampler) }
    #expect(try store.slowdowns().isEmpty)
  }

  /// The tool that does it can fail to start.
  @Test func `whoever nobody has confirmed is named again, and stays written down`() async throws {
    let sampler = sampler([Self.build], store: store)
    await look(with: sampler)
    try slowDown(Self.build)
    await look(with: sampler)
    await sampler.endAllSlowdowns()

    for _ in 0..<3 {
      #expect(await sampler.tick().fullSpeed == [Self.build.key])
      #expect(try members() == [100])
      #expect(await sampler.isEndingSlowdown)
    }

    for _ in 0..<3 { await look(with: sampler) }
    #expect(try store.slowdowns().isEmpty)
  }

  /// Whoever started them is not there any more to undo it.
  @Test func `an app that finds something slowed down at its start gives it back`() async throws {
    let daemon = Self.started(103, after: 14)
    try slowDown(Self.build)
    let sampler = sampler(
      [Self.shell, Self.build, Self.worker, daemon], from: 100, store: store)

    let sample = await look(with: sampler)

    // Launchd has to say first that it does not run the last one itself.
    #expect(sample.fullSpeed == [Self.build.key, Self.worker.key])
    #expect(await look(with: sampler).fullSpeed == [daemon.key])
    for _ in 0..<2 { await look(with: sampler) }
    #expect(try store.slowdowns().isEmpty)
  }

  @Test func `launchd is asked at once when somebody waits for its answer`() async throws {
    let daemon = Self.started(103, after: 14)
    let later = LaunchState(
      readAt: epoch.addingTimeInterval(25), person: .init(labelByPID: [103: "com.example.item"]))
    let sampler = sampler(
      [Self.build], [Self.build], [daemon], [daemon], store: store,
      launchd: [LaunchState(readAt: epoch), later])
    await look(with: sampler)
    try slowDown(Self.build)

    var samples: [Sample] = []
    for _ in 0..<4 { samples.append(await look(with: sampler)) }

    // It has started this one itself, and whoever is slow then was not slowed down by the app.
    #expect(samples.allSatisfy { $0.fullSpeed.isEmpty })
    #expect(try store.slowdowns().isEmpty)
  }

  // MARK: Without data

  @Test func `without a store nothing is slowed down`() async {
    let sampler = sampler([Self.build], store: nil)

    await sampler.endAllSlowdowns()

    let sample = await look(with: sampler)
    #expect(sample.facts.slowed.isEmpty)
    #expect(sample.fullSpeed.isEmpty)
    #expect(await !sampler.isEndingSlowdown)
  }

  /// "I could not read it" is not "there is nothing". Somebody would stay slow.
  @Test func `what is slow stays known while the records cannot be read`() async throws {
    let sampler = sampler(
      [Self.build], [Self.build], [Self.build, Self.worker], [Self.worker], store: store)
    await look(with: sampler)
    try slowDown(Self.build)
    await look(with: sampler)
    let somebody = try Database(url: url)

    try somebody.execute("ALTER TABLE slowdowns RENAME TO elsewhere")
    #expect(await look(with: sampler).facts.slowed == [Self.build.key, Self.worker.key])
    try somebody.execute("ALTER TABLE elsewhere RENAME TO slowdowns")

    #expect(await look(with: sampler).facts.slowed == [Self.worker.key])
    #expect(try members() == [101])
  }

  // MARK: The command line tool

  func monitor(_ processes: [ProcessRecord]) -> Monitor {
    Monitor(
      observer: Observer(
        source: ScriptedSource([
          Snapshot(takenAt: epoch.addingTimeInterval(20), processes: processes)
        ]), adapters: [EngineLike()]),
      launchItems: ScriptedLaunchItems([Self.launchd]), store: store, ownUser: 501)
  }

  /// The app may not have looked since, and may not run at all.
  @Test func `the command line tool says the same about who is slow, and changes nothing`() throws {
    try slowDown(Self.build)
    let written = try store.slowdowns()
    let engine = Self.started(102, below: 100, path: "/opt/bin/opencode", after: 6)

    let sample = monitor([Self.shell, Self.build, Self.worker, engine]).sample(
      over: 0, detail: .profiles)

    #expect(sample.facts.slowed == [Self.build.key, Self.worker.key])
    #expect(sample.profiles.filter(\.isSlowed).map(\.process.pid) == [100, 101])
    #expect(sample.fullSpeed.isEmpty)
    #expect(try store.slowdowns() == written)
  }

  @Test func `the command line tool leaves a record alone when nobody is slow any more`() throws {
    try slowDown(Self.build)

    #expect(monitor([Self.shell]).sample(over: 0).facts.slowed.isEmpty)

    #expect(try store.slowdowns().count == 1)
  }
}
