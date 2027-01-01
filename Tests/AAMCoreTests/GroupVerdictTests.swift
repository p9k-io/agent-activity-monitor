import AAMCore
import Foundation
import Testing

/// What the Verdicts on processes come to for the group they are in.
struct GroupVerdictTests {
  typealias Scene = VerdictScene

  /// The Verdict on every group of a made-up Mac, by its title.
  static func verdicts(in scene: Scene) -> [String: Verdict.Kind] {
    let look = scene.look
    let verdicts = GroupVerdicts(
      profiles: scene.profiler.profiles(), sessions: look.reading.sessions)
    return Dictionary(
      look.groups.map { ($0.title, verdicts.verdict(on: $0)) },
      uniquingKeysWith: { first, _ in first })
  }

  static func example(
    _ pid: Int32, parent: Int32 = 1, user: UInt32 = 501, zombie: Bool = false
  ) -> ProcessRecord {
    .make(pid, parent: parent, path: "/opt/bin/example", user: user, zombie: zombie)
  }

  @Test func `one process that must stay is enough for the group to stay`() {
    let mine = Scene(processes: [Self.example(200)])
    let shared = Scene(processes: [Self.example(200), Self.example(201, user: 0)])

    #expect(Self.verdicts(in: mine) == ["example": .yourCall])
    #expect(Self.verdicts(in: shared) == ["example": .leaveIt])
  }

  @Test func `something in use counts for more than something that comes back`() {
    let scene = Scene(
      processes: [Self.example(200), Self.example(201), Scene.browser], launch: Scene.item(),
      sockets: .connecting([(client: 70, server: 201)]))

    #expect(scene.verdict(of: 200)?.kind == .comesBack)
    #expect(scene.verdict(of: 201)?.kind == .inUse)
    #expect(Self.verdicts(in: scene)["example"] == .inUse)
  }

  @Test func `what has ended already does not count, unless there is nothing else`() {
    let parent = ProcessRecord.make(300, path: "/opt/bin/other")
    let both = Scene(
      processes: [parent, Self.example(200), Self.example(201, parent: 300, zombie: true)])
    let alone = Scene(processes: [parent, Self.example(201, parent: 300, zombie: true)])

    #expect(both.verdict(of: 201)?.kind == .leaveIt)
    #expect(Self.verdicts(in: both)["example"] == .yourCall)
    #expect(Self.verdicts(in: alone)["example"] == .leaveIt)
  }

  /// Ending its root is what ends a Session, whatever else it holds.
  @Test func `a Session has the Verdict of its root`() {
    let server = ProcessRecord.make(200, parent: 100, path: "/opt/bin/example-server")
    let helper = ProcessRecord.make(201, parent: 100, path: "/opt/bin/example-helper", user: 0)
    let scene = Scene.session(.idle, active: 2, server, helper)

    #expect(scene.verdict(of: 201)?.kind == .leaveIt)
    #expect(scene.verdict(of: 100)?.kind == .yourCall)
    #expect(Self.verdicts(in: scene)["Checkout redesign"] == .yourCall)
  }

  /// Its root is that of the engine, which runs other Sessions as well.
  @Test func `a Session without a window has no root to be judged by`() {
    let service = ProcessRecord.make(400, path: "/opt/bin/opencode")
    let tool = ProcessRecord.make(401, parent: 400, path: "/opt/bin/example-tool")
    func verdict(_ state: SessionState, _ branches: [ProcessRecord], _ idle: IdleTime? = nil)
      -> Verdict.Kind?
    {
      let session = Session(
        id: SessionID(harness: .openCode, value: "b"), root: service.key,
        project: Project(root: Scene.storefront), workingDirectory: Scene.storefront,
        title: "Import job", state: state, lastActivityAt: Scene.ago(hours: 2),
        resumeCommand: nil, markers: [:], ownsRoot: false, branches: branches.map(\.key),
        engines: [service.key])
      let scene = Scene(
        processes: [service] + branches, sessions: [session],
        engines: [Engine(root: service.key, harness: .openCode, comesBack: true)],
        idle: idle.map { [401: $0] } ?? [:])
      return Self.verdicts(in: scene)["Import job"]
    }

    // Nothing runs for it, so only what it does tells anything.
    #expect(verdict(.working, []) == .inUse)
    #expect(verdict(.idle, []) == .yourCall)
    #expect(verdict(.working, [tool], .busy(since: nil)) == .inUse)
    // It has rested for hours while the Session was at work.
    #expect(verdict(.working, [tool]) == .yourCall)
  }

  // MARK: Why it has to stay

  /// What is said about the group a process is in.
  static func reason(_ scene: Scene, of pid: Int32 = 200) throws -> String {
    let look = scene.look
    let group = try #require(look.groups.first { $0.processes.contains { $0.pid == pid } })
    return GroupVerdicts(profiles: scene.profiler.profiles(), sessions: look.reading.sessions)
      .fullVerdict(on: group).reason
  }

  static let metadata =
    "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/"
    + "Support"

  /// Its menu offers to end something, and "It belongs to macOS" would speak against that.
  @Test func `a group of which only a part has to stay names that part`() throws {
    let spotlight = Scene(processes: [
      .make(200, path: "\(Self.metadata)/mdworker_shared"),
      .make(201, path: "\(Self.metadata)/mds", user: 0),
    ])
    let browser = Scene(processes: [CleanupChoicesTests.updater, Scene.browser])
    let example = Scene(processes: [Self.example(200), Self.example(201)]).with {
      $0.protected = [201]
    }

    // As the row of the process below it says, and not as its file is called.
    #expect(try Self.reason(spotlight) == "Spotlight · index of macOS has to stay.")
    #expect(
      try Self.reason(browser, of: 70) == "Example Browser · Updater of another user has to stay.")
    #expect(try Self.reason(example) == "example has to stay. Agent Activity Monitor runs in it.")
  }

  @Test func `what holds for a whole group names none of it`() throws {
    let spotlight = Scene(processes: [
      .make(200, path: "\(Self.metadata)/mds_stores", user: 0),
      .make(201, path: "\(Self.metadata)/mds", user: 0),
      // It has ended, so it says nothing about the others.
      .make(202, path: "\(Self.metadata)/mdworker_shared", zombie: true),
    ])

    #expect(try Self.reason(spotlight) == "It belongs to macOS, not to you.")
    #expect(
      try Self.reason(Scene(processes: [Self.example(200, user: 0)]))
        == "It belongs to another user.")
  }

  /// None of them can be ended, and still no sentence is true of all.
  @Test func `a group that has to stay for more than one reason names one with its own`() throws {
    let scene = Scene(processes: [
      .make(200, path: "/usr/libexec/example", user: 0), Self.example(201, user: 0),
    ])

    #expect(try Self.reason(scene) == "example of macOS has to stay.")
  }

  @Test func `what waits to be collected does not have to stay`() throws {
    let scene = Scene(processes: [
      .make(300, path: "/opt/bin/other"), .make(301, path: "/opt/bin/another"),
      Self.example(200, parent: 300, zombie: true), Self.example(201, parent: 301, zombie: true),
    ])

    #expect(try Self.reason(scene) == "It has ended already and waits for other to collect it.")
  }
}
