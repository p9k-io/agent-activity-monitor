import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMPlatform

/// What the command line tool and the MCP server get: one look that waits for all it wants to know.
struct MonitorSampleTests {
  /// Notes in which order the parts of a Mac were asked.
  final class Order: Sendable {
    private let questions = Mutex<[String]>([])
    var asked: [String] { questions.withLock { $0 } }
    func note(_ question: String) { questions.withLock { $0.append(question) } }
  }

  struct NotingSource: ProcessSource {
    let source: ScriptedSource
    let order: Order

    func snapshot() -> Snapshot {
      order.note("processes")
      return source.snapshot()
    }
  }

  struct NotingLaunchItems: LaunchItemSource {
    let answer: LaunchState?
    let order: Order

    func state() -> LaunchState? {
      order.note("launchd")
      return answer
    }
  }

  static let hour: TimeInterval = 3600
  static let window = ProcessRecord.make(100, path: "/opt/bin/claude", startedAfter: -hour)
  static let daemon = ProcessRecord.make(300, path: "/usr/libexec/exampled", user: 0)
  static let listener = ForeignListener(pid: 300, name: "exampled", port: 631, reach: .network)
  static let table = SocketTable(listeners: [Listener(pid: 101, port: 3000, reach: .thisMac)])

  static func server(cpu: Duration = .zero) -> ProcessRecord {
    .make(
      101, parent: 100, path: "/opt/bin/node", cpu: cpu, startedAfter: -hour, terminal: false)
  }

  static func counters(after seconds: Double) -> MachineCounters {
    MachineCounters(
      takenAt: epoch.addingTimeInterval(seconds), startedAt: epoch.addingTimeInterval(-hour),
      awake: .seconds(seconds), cores: 4, busyTicks: UInt64(seconds * 100),
      totalTicks: UInt64(seconds * 400), disk: DiskBytes(read: UInt64(seconds * 500), written: 0),
      memory: MachineMemory(
        physical: 16_000, used: 6_000, swapUsed: 0, freed: nil, pressure: .normal))
  }

  let order = Order()
  let sockets = DeclaredSockets(table, foreign: [listener])
  let signatures = DeclaredSignatures()

  /// A Mac that is looked at twice, two seconds apart. The server used half a core. Shortly before
  /// that its processes are listed for the first time.
  func monitor(launch: LaunchState? = LaunchState(readAt: epoch)) -> Monitor {
    let before = [Self.window, Self.server(), Self.daemon]
    let source = ScriptedSource([
      Snapshot(takenAt: epoch.addingTimeInterval(-0.1), processes: before),
      Snapshot(takenAt: epoch, processes: before),
      Snapshot(
        takenAt: epoch.addingTimeInterval(2),
        processes: [Self.window, Self.server(cpu: .seconds(1)), Self.daemon]),
    ])
    return Monitor(
      observer: Observer(
        source: NotingSource(source: source, order: order), adapters: [ClaudeLike()]),
      machine: ScriptedMachine([Self.counters(after: 0), Self.counters(after: 2)]),
      launchItems: NotingLaunchItems(answer: launch, order: order), sockets: sockets,
      stillness: DeclaredStillness(keepAwake: [101]), signatures: signatures,
      machineRights: DeclaredMachineRights(["/opt/bin/node", "/usr/libexec/exampled"]), store: nil,
      ownUser: 501)
  }

  @Test func `a sample has what was used between two looks, as one of the app does`() throws {
    let clock = ContinuousClock()
    let began = clock.now

    let sample = monitor().sample(over: 0.05)

    #expect(clock.now - began >= .milliseconds(50))
    #expect(sample.takenAt == epoch.addingTimeInterval(2))
    #expect(sample.groups.map(\.title) == ["alpha", "exampled"])
    #expect(sample.culprits.map(\.culprit.cpuPercent) == [50])
    #expect(sample.machine?.cpuPercent == 25)
    #expect(sample.recent == [sample.machine])
    // A quarter of four cores is one, and half of that is the server.
    #expect(sample.untracedCPU == 50)
    #expect(sample.untracedDisk == 500)
  }

  @Test func `without details nobody is asked for more than findings need`() {
    let sample = monitor().sample(over: 0)

    #expect(sample.facts == MachineFacts(launch: LaunchState(readAt: epoch)))
    #expect(sample.profiles.isEmpty)
    #expect(sockets.tables.isEmpty)
    #expect(sockets.foreignQuestions.isEmpty)
    #expect(signatures.read.isEmpty)
  }

  @Test func `it waits for everything the app would have at a later look`() {
    let sample = monitor().sample(
      over: 0, detail: [.sockets, .foreignPorts, .launchItems, .signatures, .profiles])

    let signature = DeclaredSignatures.signature
    #expect(
      sample.facts
        == MachineFacts(
          sockets: Self.table, foreign: [Self.listener], launch: LaunchState(readAt: epoch),
          signatures: [
            "/opt/bin/claude": signature, "/opt/bin/node": signature,
            "/usr/libexec/exampled": signature,
          ], keepAwake: [101], mayRunMachines: [101]))
    #expect(sockets.tables == [[100, 101]])
    // Even a readable process can have the number of an earlier opener.
    #expect(sockets.foreignQuestions == [[]])
    #expect(sample.profiles.map(\.process.pid) == [100, 101, 300])
    #expect(sample.profiles.map(\.ports.count) == [0, 1, 1])
    #expect(sample.profiles[1].usage.cpuPercent == 50)
  }

  @Test func `launchd is asked last, so that no process is younger than its answer`() {
    _ = monitor().sample(over: 0)

    #expect(order.asked == ["processes", "processes", "processes", "launchd"])
  }

  /// `ps` may give no answer at one look and an answer at the next.
  @Test func `all a process has ever used is not what it uses now`() {
    func daemon(cpu: Duration) -> ProcessRecord {
      .make(300, path: "/usr/libexec/exampled", cpu: cpu, user: 0, startedAfter: -Self.hour)
    }
    let source = ScriptedSource([
      Snapshot(
        takenAt: epoch.addingTimeInterval(-0.1), processes: [daemon(cpu: .zero)],
        hasReadOtherUsers: false),
      Snapshot(takenAt: epoch, processes: [daemon(cpu: .zero)], hasReadOtherUsers: false),
      Snapshot(takenAt: epoch.addingTimeInterval(2), processes: [daemon(cpu: .seconds(900))]),
    ])
    let monitor = Monitor(
      observer: Observer(source: source, adapters: []), store: nil, ownUser: 501)

    let sample = monitor.sample(over: 0)

    #expect(sample.usage.cpuPercent(of: daemon(cpu: .zero).key) == 0)
    #expect(sample.culprits.isEmpty)
  }

  @Test func `the dialog calls a tool as the list does when its application has started it`() throws
  {
    let application = "/Applications/Example Editor.app/Contents/"
    let tool = ProcessRecord.make(
      401, parent: 400, path: application + "Resources/bin/rg", user: getuid())
    let source = ScriptedSource([
      .of(.make(400, path: application + "MacOS/Electron", user: getuid()), tool)
    ])
    let monitor = Monitor(observer: Observer(source: source, adapters: []), store: nil)

    let sample = monitor.sample(over: 0, detail: .profiles)
    let listed = try #require(sample.profiles.first { $0.process.key == tool.key })
    let proposal = try #require(
      CleanupProposer(of: sample, requests: []).proposal(
        for: .process(tool.key, withWhatItStarted: true)))

    #expect(listed.program.label == "Example Editor · rg")
    #expect(proposal.ending.map(\.name) == [listed.program.label])
  }

  // MARK: Findings

  /// Something a Session has left behind, started by nobody known.
  func findings(launch: LaunchState?) throws -> [StaleFinding] {
    let scratch = try TemporaryDirectory()
    let store = try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
    func look(_ processes: [ProcessRecord], after seconds: TimeInterval) -> [StaleFinding] {
      let monitor = Monitor(
        observer: Observer(
          source: ScriptedSource([
            Snapshot(takenAt: epoch.addingTimeInterval(seconds), processes: processes)
          ]), adapters: [ClaudeLike()]),
        launchItems: ScriptedLaunchItems([launch]), store: store, ownUser: 501)
      return monitor.findings(in: monitor.look())
    }
    let left = ProcessRecord.make(
      101, path: "/opt/bin/node", startedAfter: -Self.hour, terminal: false)
    _ = look([Self.window, Self.server()], after: 0)
    _ = look([left], after: 10)
    return look([left], after: 600)
  }

  @Test func `what launchd runs was not left behind, and without its answer nobody can tell`()
    throws
  {
    let now = epoch.addingTimeInterval(600)

    #expect(try findings(launch: LaunchState(readAt: now)).map(\.title) == ["node"])
    #expect(
      try findings(
        launch: LaunchState(readAt: now, person: .init(labelByPID: [101: "com.example.sync"]))
      ).isEmpty)
    #expect(try findings(launch: nil).isEmpty)
  }
}
