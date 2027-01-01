import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What is odd on a Mac, as the app finds it from one look to the next, and what that costs while
/// nobody looks.
struct SamplerOdditiesTests {
  static let hour: TimeInterval = 3600
  static let path = "/Users/me/Library/Example/sync"
  static let agents = "/Users/me/Library/LaunchAgents/"
  static let daemons = "/Library/LaunchDaemons/"
  static let program = ProcessRecord.make(200, path: path, startedAfter: -hour, terminal: false)
  static let broken = CodeSignature(
    signer: .invalid(status: -67061), identifier: "com.example.sync",
    file: FileStamp(size: 1, modifiedSeconds: 0, modifiedNanoseconds: 0))

  let scratch: TemporaryDirectory
  let url: URL
  let signatures = DeclaredSignatures([path: broken])

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  typealias Look = (after: TimeInterval, processes: [ProcessRecord])

  func sampler(
    _ looks: [Look], launchItems: (any LaunchItemSource)? = nil, store: Store? = nil
  ) -> Sampler {
    let source = ScriptedSource(
      looks.map { look in
        Snapshot(
          takenAt: epoch.addingTimeInterval(look.after), processes: look.processes,
          awake: .seconds(look.after))
      })
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      launchItems: launchItems, signatures: signatures, store: store, ownUser: 501)
  }

  /// The same program at each of these times.
  func looks(at times: TimeInterval...) -> [Look] { times.map { ($0, [Self.program]) } }

  /// Looks, and waits for whatever goes on beside that.
  func look(with sampler: Sampler, _ detail: SampleDetail = []) async -> Sample {
    let sample = await sampler.tick(detail)
    await sampler.settle()
    return sample
  }

  // MARK: Programs

  @Test func `who signed the programs is read once an hour, a few files at a look`() async {
    let programs = (0..<50).map { number in
      ProcessRecord.make(1_000 + Int32(number), path: "/opt/bin/tool-\(number)")
    }
    let new = ProcessRecord.make(2_000, path: "/opt/bin/new", startedAfter: 100)
    let expected: [(after: TimeInterval, read: Int, timesAsked: Int)] = [
      (0, 20, 50), (10, 40, 100), (20, 50, 130), (30, 50, 140), (40, 50, 140), (120, 50, 140),
      (3590, 50, 140), (3600, 51, 141), (3610, 51, 142), (3620, 51, 142), (7200, 51, 142),
    ]
    let sampler = sampler(
      expected.map { ($0.after, $0.after < 100 ? programs : programs + [new]) })

    for look in expected {
      _ = await self.look(with: sampler)
      #expect(signatures.read.count == look.read, "after \(look.after) seconds")
      #expect(signatures.timesAsked == look.timesAsked, "after \(look.after) seconds")
    }
  }

  @Test func `what is odd about a program is known between two readings as well`() async {
    let sampler = sampler(looks(at: 0, 10, 20, 30, 1800, 3590))

    var kinds: [[Oddity.Kind]] = []
    for _ in 1...6 { kinds.append(await look(with: sampler).oddities.map(\.kind)) }

    #expect(kinds == [[]] + Array(repeating: [.invalidSignature], count: 5))
    #expect(signatures.read == [Self.path])
  }

  /// It may run another file under the same name, and nobody has looked at that.
  @Test func `a program that started since the last reading is judged at the next one`() async {
    let second = ProcessRecord.make(201, path: Self.path, startedAfter: 100, terminal: false)
    let both = [Self.program, second]
    let looks: [(look: Look, detail: SampleDetail, odd: [Int32])] = [
      ((0, [Self.program]), [], []), ((10, [Self.program]), [], [200]), ((110, both), [], [200]),
      ((3590, both), [], [200]), ((3600, both), [], [200, 201]), ((3610, both), [], [200, 201]),
    ]
    let hidden = sampler(looks.map(\.look))
    for (look, detail, odd) in looks {
      let sample = await self.look(with: hidden, detail)
      #expect(sample.facts.oddities.map(\.process?.pid) == odd, "after \(look.after) seconds")
    }

    let shown = sampler([(0, [Self.program]), (10, [Self.program]), (110, both)])
    _ = await look(with: shown, .signatures)
    _ = await look(with: shown, .signatures)
    #expect(await look(with: shown, .signatures).facts.oddities.map(\.process?.pid) == [200, 201])
  }

  @Test func `a program that runs twice is one thing to look at, and both processes tell of it`()
    async
  {
    let second = ProcessRecord.make(201, path: Self.path, terminal: false)
    let sampler = sampler([(0, [Self.program, second])])

    _ = await look(with: sampler)
    let sample = await look(with: sampler, .profiles)

    #expect(sample.oddities.map(\.subject) == ["sync"])
    #expect(
      sample.profiles.map { $0.oddities.map(\.kind) } == [[.invalidSignature], [.invalidSignature]])
  }

  // MARK: Background items

  static func item(_ label: String, in folder: String = agents) -> LaunchItem {
    LaunchItem(
      label: label, file: folder + label + ".plist", program: "/opt/bin/example",
      everySeconds: 600, isSystemWide: folder == daemons)
  }

  /// What launchd says so many seconds after the first look.
  static func launch(
    after seconds: TimeInterval, _ labels: [String] = [], system: [String]? = [],
    exit: Int32 = 0
  ) -> LaunchState {
    func domain(_ labels: [String], in folder: String) -> LaunchState.Domain {
      LaunchState.Domain(
        lastExit: Dictionary(uniqueKeysWithValues: labels.map { ($0, exit) }),
        items: Dictionary(uniqueKeysWithValues: labels.map { ($0, item($0, in: folder)) }))
    }
    return LaunchState(
      readAt: epoch.addingTimeInterval(seconds), person: domain(labels, in: agents),
      system: system.map { domain($0, in: daemons) })
  }

  @Test func `a new background item is told, and nothing that was there at first`() async throws {
    let store = try Store(url: url)
    let first = sampler(
      looks(at: 0, 10, 3600, 3610),
      launchItems: ScriptedLaunchItems([
        Self.launch(after: 0, ["one"]), Self.launch(after: 3600, ["one", "two"]),
      ]), store: store)

    var odd: [[Oddity]] = []
    for _ in 1...4 { odd.append(await look(with: first).oddities.filter { $0.item != nil }) }

    #expect(odd.map { $0.map(\.subject) } == [[], [], [], ["two"]])
    #expect(odd.last?.map(\.explanation) == ["This background item appeared 10s ago."])

    // The app was started again a day later.
    let day = 24 * Self.hour
    let later = sampler(
      looks(at: day, day + 10),
      launchItems: ScriptedLaunchItems([Self.launch(after: day, ["one", "two"])]),
      store: try Store(url: url))
    _ = await look(with: later)
    #expect(
      await look(with: later).oddities.compactMap(\.item) == [Self.agents + "two.plist"])
  }

  /// Without that there is no telling a new one from one that has always been there.
  @Test func `nothing is new when the app cannot open its data`() async {
    let sampler = sampler(
      looks(at: 0, 3600, 3610),
      launchItems: ScriptedLaunchItems([
        Self.launch(after: 0), Self.launch(after: 3600, ["one"]),
      ]))

    for _ in 1...3 {
      #expect(await look(with: sampler).oddities.compactMap(\.item) == [])
    }
  }

  @Test func `an item counts as failing after two readings, until one says that it worked`() async {
    let shown: SampleDetail = .launchItems
    let launchItems = ScriptedLaunchItems([
      Self.launch(after: 0, ["one"], exit: 1), Self.launch(after: 30, ["one"], exit: 1),
      Self.launch(after: 60, ["one"]),
    ])
    let sampler = sampler(looks(at: 0, 3, 30, 33, 60, 63), launchItems: launchItems)

    var odd: [[Oddity.Kind]] = []
    for _ in 1...6 {
      odd.append(await look(with: sampler, shown).oddities.filter { $0.item != nil }.map(\.kind))
    }

    #expect(launchItems.timesAsked == 3)
    #expect(odd == [[], [], [], [.failing], [.failing], []])
  }

  // MARK: Gone and back

  /// The app forgets what is gone every three hours. An update takes an item away for a moment,
  /// and launchd can be silent about the whole Mac for a while.
  @Test(arguments: [
    (label: "one", isBackAt: 5, isNew: false), ("one", 10, true),
    // launchd says nothing about daemons in the meantime.
    ("silent", 10, false),
  ])
  func `an item that comes back is new only when it was gone for good`(
    label: String, isBackAt: Int, isNew: Bool
  ) async throws {
    let isSilent = label == "silent"
    let answers = (0...11).map { hour -> LaunchState in
      let isThere = hour == 0 || hour >= isBackAt
      return Self.launch(
        after: Double(hour) * Self.hour, ["other"] + (isThere && !isSilent ? [label] : []),
        system: isSilent ? (isThere ? [label] : nil) : [])
    }
    let sampler = sampler(
      (0...12).map { (Double($0) * Self.hour, [Self.program]) },
      launchItems: ScriptedLaunchItems(answers), store: try Store(url: url))

    var last: [Oddity] = []
    for _ in 0...12 { last = await look(with: sampler).oddities }

    #expect(last.filter { $0.kind == .newItem }.map(\.subject) == (isNew ? [label] : []))
  }

  // MARK: This Is Fine

  @Test func `what a person said is fine is not told again, not even when nobody can read that`()
    async throws
  {
    let store = try Store(url: url)
    let sampler = sampler(looks(at: 0, 10, 20, 30), store: store)
    _ = await look(with: sampler)

    let odd = try #require(await look(with: sampler).oddities.first)
    try store.dismiss(odd.id, at: epoch)
    #expect(await look(with: sampler).oddities == [])

    try Database(url: url).execute("DROP TABLE dismissed")
    #expect(await look(with: sampler).oddities == [])
  }
}
