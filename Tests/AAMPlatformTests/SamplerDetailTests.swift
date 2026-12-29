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
    signatures: (any SignatureSource)? = nil,
    machineRights: (any MachineRightsSource)? = DeclaredMachineRights(),
    projects: any ProjectResolver = DirectoryAsProject()
  ) -> Sampler {
    let source = ScriptedSource(
      looks.map { Snapshot(takenAt: epoch.addingTimeInterval($0.after), processes: $0.processes) })
    return Sampler(
      source: source,
      observer: Observer(source: source, adapters: [ClaudeLike()], projects: projects),
      launchItems: launchItems, sockets: sockets, stillness: stillness, signatures: signatures,
      machineRights: machineRights, store: nil, ownUser: 501)
  }

  /// The same Mac at each of these times.
  func looks(at times: TimeInterval...) -> [Look] { times.map { ($0, Self.mac) } }

  // MARK: What is read during a look

  @Test func `nobody is asked for what nobody wants to know`() async {
    let sockets = DeclaredSockets(foreign: [])
    let signatures = DeclaredSignatures()
    let sampler = sampler(
      looks(at: 0, 10, 20), sockets: sockets, stillness: DeclaredStillness(keepAwake: [100]),
      signatures: signatures)

    // Once an hour the app itself wants to know who signed the programs.
    for _ in 1...2 {
      _ = await sampler.tick()
      await sampler.settle()
    }
    let timesAsked = signatures.timesAsked
    let sample = await sampler.tick()

    #expect(sample.facts == MachineFacts())
    #expect(sample.profiles.isEmpty)
    #expect(sockets.tables.isEmpty)
    #expect(sockets.foreignQuestions.isEmpty)
    #expect(signatures.read.count == Self.mac.count)
    #expect(signatures.timesAsked == timesAsked)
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
      (33, [], false, 2),
      // Whoever comes back does not wait until it is time again.
      (43, shown, true, 3), (46, shown, true, 3), (73, shown, true, 4),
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

  /// Nobody asks for them while the window cannot be seen, and then the list would be shorter for a
  /// moment each time somebody uncovers it. When nobody can tell any more, that is an answer too.
  @Test(arguments: [[632], nil] as [[UInt16]?])
  func `the last answer about ports of others holds until there is a new one`(
    new: [UInt16]?
  ) async {
    func listeners(_ ports: [UInt16]?) -> [ForeignListener]? {
      ports?.map { ForeignListener(pid: 300, name: "exampled", port: $0, reach: .network) }
    }
    let sockets = DeclaredSockets(foreign: listeners([631]))
    let sampler = sampler(looks(at: 0, 3, 6, Self.hour, Self.hour + 3), sockets: sockets)

    var known: [[UInt16]?] = []
    var isReading: [Bool] = []
    for detail in [.foreignPorts, .foreignPorts, [], .foreignPorts, .foreignPorts] as [SampleDetail]
    {
      let facts = await sampler.tick(detail).facts
      known.append(facts.foreign?.map(\.port))
      isReading.append(facts.isReadingForeign)
      await sampler.settle()
      if detail == [] { sockets.change(foreign: listeners(new)) }
    }

    #expect(known == [nil, [631], nil, [631], new])
    #expect(isReading == [true, false, false, true, false])
  }

  /// Whoever comes back an hour later would take it for a new one, and other ports for free.
  @Test func `an answer that comes when nobody looks any more is an old one`() async {
    let listener = ForeignListener(pid: 300, name: "exampled", port: 631, reach: .network)
    let sockets = DeclaredSockets(foreign: [listener], isSlow: true)
    let sampler = sampler(looks(at: 0, 3, Self.hour), sockets: sockets)

    _ = await sampler.tick(.foreignPorts)
    _ = await sampler.tick()
    sockets.letAnswer()
    await sampler.settle()
    let facts = await sampler.tick(.foreignPorts).facts
    sockets.letAnswer()
    await sampler.settle()

    #expect(facts.foreign == [listener])
    #expect(facts.isReadingForeign)
  }

  /// After an hour the number of somebody who has ended can belong to a process of the person, and
  /// the port would pass for one of that process.
  @Test func `a process of the person does not get the port of who had its number before`() async {
    let listener = ForeignListener(pid: 300, name: "exampled", port: 631, reach: .network)
    let sockets = DeclaredSockets(foreign: [listener])
    let sampler = sampler(
      [(0, Self.mac), (Self.hour, [Self.claude, .make(300, path: "/opt/bin/node")])],
      sockets: sockets)

    _ = await sampler.tick([.sockets, .foreignPorts])
    await sampler.settle()
    let facts = await sampler.tick([.sockets, .foreignPorts]).facts

    #expect(facts.foreign == [])
  }

  /// Its port would be missing from both answers otherwise, and pass for a free one.
  @Test func `whoever macOS does not let us ask is asked about like a stranger`() async {
    let sockets = DeclaredSockets(SocketTable(unreadable: [101]), foreign: [])
    let sampler = sampler(looks(at: 0), sockets: sockets)

    _ = await sampler.tick([.sockets, .foreignPorts])
    await sampler.settle()

    #expect(sockets.foreignQuestions == [[100]])
  }

  /// As with `ssh -f -N -L 5432:…`: 200 has opened the port, handed it to 201 and ended. macOS goes
  /// on naming 200 for as long as somebody holds the port.
  private struct HandedOn: SocketSource {
    func table(of pids: [Int32]) -> SocketTable {
      SocketTable(
        listeners: pids.contains(201) ? [Listener(pid: 201, port: 5432, reach: .thisMac)] : [])
    }

    func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? {
      [ForeignListener(pid: 200, name: "ssh", port: 5432, reach: .thisMac)]
    }
  }

  /// The ports of others are asked for at the first of these looks only.
  @Test(arguments: [
    // It ends before the next look, some looks later, or it has only been there since the second.
    [true, false, false], [true, true, false], [false, true, false],
  ])
  func `a port that was handed on is free as soon as whoever held it has ended`(isThere: [Bool])
    async
  {
    let tunnel = ProcessRecord.make(201, path: "/usr/bin/ssh")
    let looks = isThere.enumerated().map { number, isThere in
      (after: TimeInterval(number) * 3, processes: isThere ? Self.mac + [tunnel] : Self.mac)
    }
    let sampler = sampler(looks, sockets: HandedOn())

    var holders: [[Int32]] = []
    for _ in looks {
      let sample = await sampler.tick([.profiles, .sockets, .foreignPorts])
      holders.append(PortList(facts: sample.facts, profiles: sample.profiles).taken.map(\.pid))
      await sampler.settle()
    }

    #expect(holders == isThere.map { $0 ? [201] : [] })
  }

  /// The ports of others are not asked for then, but every look at the processes tells who holds one.
  @Test func `a port that was handed on while another section was on show is not taken any more`()
    async
  {
    let tunnel = ProcessRecord.make(201, path: "/usr/bin/ssh")
    let sampler = sampler(
      [(0, Self.mac), (3, Self.mac + [tunnel]), (6, Self.mac)], sockets: HandedOn())

    _ = await sampler.tick([.sockets, .foreignPorts])
    await sampler.settle()
    _ = await sampler.tick(.sockets)
    let facts = await sampler.tick([.sockets, .foreignPorts]).facts

    #expect(facts.foreign == [])
    #expect(facts.isReadingForeign)
  }

  /// A person waits for an answer that is still to come, and not for one that nobody can give.
  @Test(arguments: [DeclaredSockets(foreign: nil), nil])
  func `ports of others nobody could find out are not taken for free ones`(
    sockets: DeclaredSockets?
  ) async {
    let sampler = sampler(looks(at: 0, 3, 30, 33), sockets: sockets)

    var isReading: [Bool] = []
    for _ in 1...4 {
      let facts = await sampler.tick(.foreignPorts).facts
      #expect(facts.foreign == nil)
      isReading.append(facts.isReadingForeign)
      await sampler.settle()
    }

    // The next try does not take back that the last one failed.
    #expect(isReading == [true, false, false, false])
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

  // MARK: Virtual machines

  @Test func `whoever makes a dialog hears of a virtual machine as the Verdict does`() async throws
  {
    let rights = DeclaredMachineRights(["/opt/bin/node"])
    let sampler = sampler(
      Self.leftBehind, launchItems: ScriptedLaunchItems([LaunchState(readAt: epoch)]),
      sockets: DeclaredSockets(), stillness: DeclaredStillness(keepAwake: []),
      machineRights: rights)
    for _ in 1...3 { _ = await sampler.tick() }
    await sampler.settle()
    #expect(rights.questions.isEmpty)

    let shown = await sampler.tick([.profiles, .sockets])
    // As the app does before it opens one.
    let asked = await sampler.tick(.sockets)

    func cautions(_ sample: Sample) throws -> [String] {
      try #require(
        CleanupProposer(
          reading: sample.observation,
          planner: CleanupPlanner(ownUser: 501, protectingAppIn: sample.observation.tree),
          memory: sample.memory, findings: sample.findings, groups: sample.groups, requests: [],
          facts: sample.facts
        ).proposal(for: .findings(sample.findings.map(FindingReference.init)))
      ).cautions.map(\.key)
    }
    #expect(
      shown.profiles.first?.verdict.reason.contains("a virtual machine may run in it") == true)
    #expect(try cautions(shown) == ["containers"])
    #expect(try cautions(asked) == ["containers"])
    // Nobody can end what others run, so nobody asks about that.
    #expect(rights.questions == [[101], [101]])
  }
}
