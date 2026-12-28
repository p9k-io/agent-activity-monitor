import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMPlatform

/// What a look finds out besides the processes, when it does, and that it waits for nobody.
struct SamplerDetailTests {
  typealias Look = (after: TimeInterval, processes: [ProcessRecord])

  static let hour: TimeInterval = 3600
  static let claude = ProcessRecord.make(100, path: "/opt/bin/claude", startedAfter: -hour)
  static let server = ProcessRecord.make(
    101, parent: 100, path: "/opt/bin/node", startedAfter: -hour, terminal: false)
  static let foreign = ProcessRecord.make(300, path: "/usr/libexec/exampled", user: 0)
  static let mac = [claude, server, foreign]

  func sampler(
    _ looks: [Look], launchItems: (any LaunchItemSource)? = nil,
    sockets: (any SocketSource)? = nil, stillness: (any StillnessSource)? = nil,
    signatures: (any SignatureSource)? = nil, projects: any ProjectResolver = DirectoryAsProject()
  ) -> Sampler {
    let source = ScriptedSource(
      looks.map { Snapshot(takenAt: epoch.addingTimeInterval($0.after), processes: $0.processes) })
    return Sampler(
      source: source,
      observer: Observer(source: source, adapters: [ClaudeLike()], projects: projects),
      launchItems: launchItems, sockets: sockets, stillness: stillness, signatures: signatures,
      store: nil, ownUser: 501)
  }

  /// The same Mac at each of these times.
  func looks(at times: TimeInterval...) -> [Look] { times.map { ($0, Self.mac) } }

  // MARK: What is read during a look

  @Test func `nobody is asked for what nobody wants to know`() async {
    let sockets = DeclaredSockets(foreign: [])
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      looks(at: 0, 10), sockets: sockets, stillness: DeclaredStillness(keepAwake: [100]),
      signatures: signatures)

    _ = await sampler.tick()
    await sampler.settle()
    let sample = await sampler.tick()

    #expect(sample.facts == MachineFacts())
    #expect(sample.profiles.isEmpty)
    #expect(sockets.tables.isEmpty)
    #expect(sockets.foreignQuestions.isEmpty)
    #expect(signatures.read.isEmpty)
    #expect(signatures.timesAsked == 0)
  }

  @Test func `sockets come from the processes of the person, with who keeps the Mac awake`() async {
    let table = SocketTable(listeners: [Listener(pid: 101, port: 3000, reach: .thisMac)])
    let sockets = DeclaredSockets(table)

    let sample = await sampler(
      looks(at: 0), sockets: sockets, stillness: DeclaredStillness(keepAwake: [101])
    ).tick(.sockets)

    #expect(sample.facts.sockets == table)
    #expect(sample.facts.keepAwake == [101])
    #expect(sockets.tables == [[100, 101]])
  }

  @Test func `what macOS does not say stays unknown`() async {
    let sample = await sampler(
      looks(at: 0), sockets: DeclaredSockets(), stillness: DeclaredStillness(keepAwake: nil)
    ).tick(.sockets)

    #expect(sample.facts.sockets == SocketTable())
    #expect(sample.facts.keepAwake == nil)
  }

  /// A server that its Session left behind five minutes after the first look, seen every five.
  static let leftBehind: [Look] =
    [(0, mac)]
    + (1...4).map { number in
      (
        Double(number) * 300,
        [
          .make(101, path: "/opt/bin/node", startedAfter: -hour, terminal: false), foreign,
        ]
      )
    }

  @Test func `profiles say what the whole look found`() async {
    let sampler = sampler(
      Self.leftBehind, launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]),
      sockets: DeclaredSockets(), stillness: DeclaredStillness(keepAwake: []))
    for _ in 1...3 { _ = await sampler.tick() }
    await sampler.settle()

    let blind = await sampler.tick(.profiles)
    let sample = await sampler.tick([.profiles, .sockets])

    #expect(blind.profiles.map(\.process) == blind.observation.snapshot.processes)
    #expect(
      blind.profiles.first?.verdict.reason
        == "Its Session ended 10m ago, but macOS does not say who is connected to it.")
    #expect(sample.findings.map(\.kind) == [.ownerlessLeftover])
    #expect(sample.profiles.first?.verdict == Verdict(.canGo, "Its Session ended 15m ago."))
    #expect(sample.profiles.last?.verdict.kind == .leaveIt)
  }

  /// Knows that whatever it is asked about is a worktree of one Project, and counts how often.
  final class Worktrees: ProjectResolver {
    private let asked = Mutex(0)
    var timesAsked: Int { asked.withLock { $0 } }

    func project(for directory: String) -> Project {
      asked.withLock { $0 += 1 }
      return Project(root: "/work/alpha")
    }
  }

  @Test func `profiles know the app, and what lies in a worktree of a Project`() async {
    let app = ProcessRecord.make(
      400,
      path: "/Applications/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor")
    let script = ProcessRecord.make(
      410, parent: 100, path: "/opt/bin/python3",
      arguments: ["python3", "/work/_worktrees/fix-login/train.py"])
    let projects = Worktrees()
    let mac = [Self.claude, app, script]
    let sampler = sampler([(0, mac), (3, mac)], projects: projects)

    _ = await sampler.tick(.profiles)
    let profiles = await sampler.tick(.profiles).profiles

    #expect(profiles.map(\.process.pid) == [100, 400, 410])
    #expect(profiles[1].verdict.reason == "This is Agent Activity Monitor itself.")
    #expect(profiles[2].summary == "train.py, a script of alpha.")
    // The disk is asked at the first look. No process moves its script.
    #expect(projects.timesAsked == 1)
  }

  // MARK: What launchd runs

  @Test func `a look never waits for launchd`() async {
    let answer = LaunchState(readAt: epoch)
    let launchItems = HangingLaunchItems(answer)
    let sampler = sampler(looks(at: 0, 3, 6), launchItems: launchItems)

    let first = await sampler.tick(.launchItems)
    let second = await sampler.tick(.launchItems)
    launchItems.letAnswer()
    await sampler.settle()
    let third = await sampler.tick(.launchItems)

    #expect([first, second].map(\.facts.launch) == [nil, nil])
    #expect(third.facts.launch == answer)
  }

  @Test func `launchd is not asked a second time while it hangs`() async {
    let launchItems = HangingLaunchItems(LaunchState(readAt: epoch))
    let sampler = sampler(looks(at: 0, 40), launchItems: launchItems)

    _ = await sampler.tick(.launchItems)
    _ = await sampler.tick(.launchItems)
    launchItems.letAnswer()
    await sampler.settle()

    #expect(launchItems.timesAsked == 1)
  }

  @Test func `launchd is asked at first, once an hour, and more often for whoever shows it`() async
  {
    let launchItems = ScriptedLaunchItems((0...9).map { _ in LaunchState(readAt: epoch) })
    let shown: SampleDetail = .launchItems
    let looks: [(after: TimeInterval, detail: SampleDetail, timesAsked: Int)] = [
      (0, [], 1), (10, [], 1), (40, [], 1), (43, shown, 2), (72, shown, 2), (73, shown, 3),
      (3_672, [], 3), (3_673, [], 4),
    ]
    let sampler = sampler(looks.map { ($0.after, Self.mac) }, launchItems: launchItems)

    for look in looks {
      _ = await sampler.tick(look.detail)
      await sampler.settle()
      #expect(launchItems.timesAsked == look.timesAsked, "after \(look.after) seconds")
    }
  }

  @Test func `launchd is asked again about a leftover it may have started since`() async {
    let worker = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/worker", startedAfter: 30, terminal: false)
    let left = ProcessRecord.make(200, path: "/opt/bin/worker", startedAfter: 30, terminal: false)
    let launchItems = ScriptedLaunchItems([
      LaunchState(readAt: epoch), LaunchState(readAt: epoch.addingTimeInterval(600)),
    ])
    let sampler = sampler(
      [
        (0, [Self.claude]), (100, [Self.claude, worker]), (400, [left]), (600, [left]),
        (610, [left]),
      ], launchItems: launchItems)

    var samples: [Sample] = []
    var timesAsked: [Int] = []
    for _ in 1...5 {
      samples.append(await sampler.tick())
      await sampler.settle()
      timesAsked.append(launchItems.timesAsked)
    }

    #expect(timesAsked == [1, 1, 1, 2, 2])
    #expect(samples.map { $0.findings.map(\.title) } == [[], [], [], [], ["worker"]])
  }

  // MARK: Ports of others

  @Test func `ports of others are asked for now and then while somebody looks at them`() async {
    let listener = ForeignListener(pid: 300, name: "exampled", port: 631, reach: .network)
    let sockets = DeclaredSockets(foreign: [listener])
    let shown: SampleDetail = .foreignPorts
    let looks: [(after: TimeInterval, detail: SampleDetail, known: Bool, timesAsked: Int)] = [
      (0, shown, false, 1), (3, shown, true, 1), (29, shown, true, 1), (30, shown, true, 2),
      // An hour later they would be long outdated.
      (33, [], false, 2), (36, shown, false, 3), (39, shown, true, 3),
    ]
    let sampler = sampler(looks.map { ($0.after, Self.mac) }, sockets: sockets)

    for look in looks {
      let sample = await sampler.tick(look.detail)
      await sampler.settle()
      #expect(sample.facts.foreign == (look.known ? [listener] : nil), "after \(look.after)")
      #expect(sockets.foreignQuestions.count == look.timesAsked, "after \(look.after)")
    }
    #expect(sockets.foreignQuestions.allSatisfy { $0 == [100, 101] })
  }

  @Test func `ports of others nobody could find out are not taken for free ones`() async {
    let sampler = sampler(looks(at: 0, 3), sockets: DeclaredSockets(foreign: nil))

    _ = await sampler.tick(.foreignPorts)
    await sampler.settle()

    #expect(await sampler.tick(.foreignPorts).facts.foreign == nil)
  }

  // MARK: Signatures

  @Test func `files are read a few at a time, and each of them once`() async {
    let programs = (0..<50).map { number in
      ProcessRecord.make(1_000 + Int32(number), path: "/opt/bin/tool-\(number)")
    }
    let twice = ProcessRecord.make(2_000, path: "/opt/bin/tool-0")
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      (0..<5).map { (Double($0) * 3, programs + [twice]) }, signatures: signatures)

    var known: [Int] = []
    for _ in 1...5 {
      known.append(await sampler.tick(.signatures).facts.signatures.count)
      await sampler.settle()
    }

    #expect(known == [0, 20, 40, 50, 50])
    // Nobody asks again about those that are known. A look at a file is not free.
    #expect(signatures.timesAsked == 50 + 50 + 30 + 10)
    #expect(signatures.read.count == 50)
    #expect(Set(signatures.read) == Set(programs.map(\.executablePath)))
  }

  @Test func `a file that was replaced is another one only for who has started it since`() async {
    let path = "/opt/bin/tool"
    let first = ProcessRecord.make(1_000, path: path)
    let second = ProcessRecord.make(1_001, path: path, startedAfter: 7)
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      [(0, [first]), (3, [first]), (6, [first]), (9, [first, second]), (12, [first, second])],
      signatures: signatures)

    var known: [Bool] = []
    for look in 1...5 {
      if look == 3 { signatures.replace(path) }
      known.append(await sampler.tick(.signatures).facts.signatures[path] != nil)
      await sampler.settle()
    }

    #expect(known == [false, true, true, false, true])
    #expect(signatures.read == [path, path])
  }

  @Test func `a process that has become that program since has started the new file as well`() async
  {
    let path = "/opt/bin/tool"
    let first = ProcessRecord.make(1_000, path: path)
    let before = ProcessRecord.make(1_001, path: "/bin/zsh")
    let after = ProcessRecord.make(1_001, path: path)
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      [(0, [first, before]), (3, [first, before]), (6, [first, after])], signatures: signatures)

    _ = await sampler.tick(.signatures)
    await sampler.settle()
    let known = await sampler.tick(.signatures)
    signatures.replace(path)
    let later = await sampler.tick(.signatures)

    #expect(known.facts.signatures[path] != nil)
    #expect(later.facts.signatures[path] == nil)
  }

  // MARK: Signatures of what is Stale

  static let others = (0..<50).map {
    ProcessRecord.make(1_000 + Int32($0), path: "/opt/bin/tool-\($0)")
  }
  /// What a Session leaves behind that ends after the first look.
  static let left = ProcessRecord.make(
    101, path: "/opt/bin/node", startedAfter: -hour, terminal: false)
  static let leaving: [Look] =
    [(0, others + [claude, server])] + [10, 600, 603].map { ($0, others + [left]) }

  /// What the last look says about it, and which files were read in which order.
  func signatures(asking detail: SampleDetail) async -> (last: Sample, read: [String]) {
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      Self.leaving,
      launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch.addingTimeInterval(700))]),
      signatures: signatures)
    for _ in Self.leaving.dropLast() {
      _ = await sampler.tick(detail)
      await sampler.settle()
    }
    return (await sampler.tick(detail), signatures.read)
  }

  @Test func `whether something Stale can go is known without anybody asking for signatures`()
    async
  {
    let (sample, read) = await signatures(asking: .profiles)

    #expect(sample.findings.map(\.title) == ["node"])
    #expect(sample.facts.signatures == ["/opt/bin/node": DeclaredSignatures.signature])
    #expect(read == ["/opt/bin/node"])
  }

  @Test func `whoever asks for all of them gets those of what is Stale first`() async {
    let (sample, read) = await signatures(asking: [.profiles, .signatures])

    #expect(sample.findings.map(\.title) == ["node"])
    // Two looks read twenty files each before anything was Stale.
    #expect(read.firstIndex(of: "/opt/bin/node") == 40)
    // Each file once, although two processes could ask for it.
    #expect(read.count == Set(read).count)
    #expect(read.count == 51)
  }

  @Test func `without profiles nobody needs them`() async {
    let (sample, read) = await signatures(asking: [])

    #expect(sample.findings.map(\.title) == ["node"])
    #expect(read.isEmpty)
  }
}
