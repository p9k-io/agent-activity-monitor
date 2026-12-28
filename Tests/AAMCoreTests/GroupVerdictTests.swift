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
}
