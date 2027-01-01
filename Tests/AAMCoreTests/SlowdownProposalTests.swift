import AAMCore
import Foundation
import Testing

/// Whom a person slows down when they ask for it, and who is never among them.
struct SlowdownProposalTests {
  /// A script a Session runs, and what that has started.
  static let script = ProcessRecord.make(
    110, parent: 100, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"])
  static let worker = ProcessRecord.make(111, parent: 110, path: "/opt/bin/worker")
  static let building = VerdictScene.session(.working, script, worker)

  /// A window of OpenCode that has started the shared service, and a tool that runs in there.
  static let window = ProcessRecord.make(
    200, parent: 90, path: "/opt/bin/opencode", cwd: VerdictScene.storefront, terminal: true)
  static let engine = ProcessRecord.make(
    300, parent: 200, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--service"])
  static let tool = ProcessRecord.make(
    310, parent: 300, path: "/opt/bin/node", arguments: ["node", "jobs/import.mjs"])
  static let toolWorker = ProcessRecord.make(311, parent: 310, path: "/opt/bin/worker")
  static let served = VerdictScene(
    processes: [VerdictScene.terminal, VerdictScene.shell, window, engine, tool, toolWorker],
    sessions: [
      .make(
        "b", root: window, harness: .openCode, project: VerdictScene.storefront,
        title: "Import job", state: .working, branches: [tool], engines: [engine])
    ],
    engines: [Engine(root: engine.key, harness: .openCode, comesBack: true)])

  func proposed(for process: ProcessRecord, in scene: VerdictScene) -> Slowdown? {
    scene.look.proposer.slowdown(of: .process(process.key, withWhatItStarted: true))
  }

  // MARK: Who is in it

  @Test func `a process is slowed down with everything it has started`() throws {
    let slowdown = try #require(proposed(for: Self.script, in: Self.building))

    #expect(slowdown.root == Self.script.key)
    #expect(slowdown.id == Self.script.key)
    #expect(slowdown.members == [Self.script.key, Self.worker.key])
    #expect(slowdown.since == VerdictScene.now)
    // The name is stored, so it must not come from the command line.
    #expect(slowdown.name == "node")
  }

  @Test func `a Session is slowed down with everything below its window`() throws {
    let scene = Self.building
    let slowdown = try #require(scene.look.proposer.slowdown(of: .session(scene.id("a"))))

    #expect(slowdown.root == VerdictScene.window.key)
    #expect(
      slowdown.members == [VerdictScene.window.key, Self.script.key, Self.worker.key])
  }

  @Test func `what is slowed down already stays with the slowdown it is in`() throws {
    let scene = Self.building.with { $0.slowed = [Self.worker.key] }

    #expect(try #require(proposed(for: Self.script, in: scene)).members == [Self.script.key])
    #expect(proposed(for: Self.worker, in: scene) == nil)
  }

  // MARK: Who is found later

  /// Whatever they have started before they were slow themselves runs at full speed.
  @Test func `what the members have started since the look is found`() {
    let slowdown = Slowdown(
      root: Self.script.key, name: "node", members: [Self.script.key, Self.worker.key],
      since: VerdictScene.now)
    let new = { (pid: Int32, parent: Int32, user: UInt32) in
      ProcessRecord.make(pid, parent: parent, path: "/opt/bin/worker", user: user)
    }
    let before = Self.building.with { $0.processes.append(new(120, 110, 501)) }.processes
    let after =
      before + [
        new(121, 111, 501), new(122, 121, 501), new(123, 110, 0), new(124, 123, 501),
        new(125, 120, 501), new(126, 100, 501), new(127, 110, 501), new(128, 127, 501),
      ]

    let found = slowdown.startedSince(
      Snapshot(takenAt: VerdictScene.now, processes: before),
      in: Snapshot(takenAt: VerdictScene.now, processes: after),
      planner: CleanupPlanner(ownUser: 501, protected: [127]))

    // Neither what ran by then and was left out, nor what others start.
    let pids = found.map(\.pid)
    #expect(pids.sorted() == [121, 122, 124])
    // Whoever is slow already hands it on to whatever they start from then on.
    #expect(pids.first == 121)
  }

  @Test func `whoever has the number of a member that has ended is not found`() {
    let gone = ProcessRecord.make(112, parent: 110, path: "/opt/bin/worker")
    let slowdown = Slowdown(
      root: Self.script.key, name: "node", members: [Self.script.key, gone.key],
      since: VerdictScene.now)
    let before = Self.building.processes
    let other = ProcessRecord.make(112, parent: 100, path: "/opt/bin/worker", startedAfter: 60)
    let child = ProcessRecord.make(113, parent: 112, path: "/opt/bin/worker", startedAfter: 61)

    let found = slowdown.startedSince(
      Snapshot(takenAt: VerdictScene.now, processes: before + [gone]),
      in: Snapshot(takenAt: VerdictScene.now, processes: before + [other, child]),
      planner: CleanupPlanner(ownUser: 501, protected: []))

    #expect(found.isEmpty)
  }

  /// A look has written them down before anybody could slow them down. By now their parent is gone.
  @Test func `whoever was written down since the look is found without a parent as well`() {
    let orphan = ProcessRecord.make(130, path: "/opt/bin/worker")
    let child = ProcessRecord.make(131, parent: 130, path: "/opt/bin/worker", startedAfter: 1)
    let slowdown = Slowdown(
      root: Self.script.key, name: "node",
      members: [Self.script.key, Self.worker.key, child.key, orphan.key], since: VerdictScene.now)
    let before = Self.building.processes

    let found = slowdown.startedSince(
      Snapshot(takenAt: VerdictScene.now, processes: before),
      in: Snapshot(takenAt: VerdictScene.now, processes: before + [orphan, child]),
      planner: CleanupPlanner(ownUser: 501, protected: []))

    #expect(found == [orphan.key, child.key])
  }

  // MARK: Who is not

  @Test func `whoever belongs to somebody else or is needed by the Mac is left out`() throws {
    let foreign = ProcessRecord.make(112, parent: 110, path: "/opt/bin/backup", user: 0)
    let scene = Self.building.with { $0.processes.append(foreign) }

    #expect(
      try #require(proposed(for: Self.script, in: scene)).members
        == [Self.script.key, Self.worker.key])
    #expect(proposed(for: foreign, in: scene) == nil)
    #expect(proposed(for: Self.script, in: scene.with { $0.protected = [110] }) == nil)
  }

  @Test func `a window that has started the shared service does not take it along`() throws {
    // A Session of another Harness, whose own work does not run in there.
    let scene = Self.served.with {
      $0.sessions = [
        .make("c", root: Self.window, project: VerdictScene.storefront, state: .working)
      ]
    }

    let slowdown = try #require(scene.look.proposer.slowdown(of: .session(scene.id("c"))))

    #expect(slowdown.members == [Self.window.key])
  }

  @Test func `a Session in an engine is not slowed down as a whole, its tool is`() throws {
    let scene = Self.served
    let session = try #require(scene.sessions.first)

    #expect(scene.look.proposer.slowdown(of: .session(session.id)) == nil)
    #expect(
      session.cannotSlowDownReason
        == "Its work runs in OpenCode's own server. Slow down its processes one by one.")
    #expect(
      try #require(proposed(for: Self.tool, in: scene)).members
        == [Self.tool.key, Self.toolWorker.key])
    #expect(Self.building.sessions.first?.cannotSlowDownReason == nil)
  }

  /// It has no window of its own, and nobody can tell which engine does its work.
  @Test func `a Session without a window is not slowed down as a whole either`() {
    let scene = Self.served.with {
      $0.sessions = [
        .make(
          "d", root: Self.engine, harness: .openCode, project: VerdictScene.storefront,
          state: .working, ownsRoot: false)
      ]
    }

    #expect(scene.sessions[0].cannotSlowDownReason != nil)
    #expect(scene.look.proposer.slowdown(of: .session(scene.id("d"))) == nil)
  }

  /// In every tab a program of root runs the shell. Nobody can slow that down.
  @Test func `a terminal application takes its shells along, and not what runs them for root`()
    throws
  {
    let terminal = ProcessRecord.make(
      600, path: "/Applications/Example.app/Contents/MacOS/Example")
    let login = ProcessRecord.make(601, parent: 600, path: "/usr/bin/login", user: 0)
    let shell = ProcessRecord.make(602, parent: 601, path: "/bin/zsh", terminal: true)

    let slowdown = try #require(
      proposed(for: terminal, in: VerdictScene(processes: [terminal, login, shell])))

    #expect(slowdown.members == [terminal.key, shell.key])
  }

  @Test func `what is gone cannot be slowed down`() {
    let gone = ProcessRecord.make(110, path: "/opt/bin/node", startedAfter: 60)

    #expect(proposed(for: gone, in: Self.building) == nil)
  }

  // MARK: Groups

  @Test func `a group is slowed down when it is a single tree, and not when it is several`() throws
  {
    let first = ProcessRecord.make(400, path: "/opt/bin/worker")
    let child = ProcessRecord.make(401, parent: 400, path: "/opt/bin/worker")
    let second = ProcessRecord.make(410, path: "/opt/bin/worker")
    func slowdown(_ processes: ProcessRecord...) throws -> Slowdown? {
      let look = VerdictScene(processes: processes).look
      let group = try #require(look.groups.first { $0.processes.contains(first.key) })
      return look.proposer.slowdown(of: .group(group.id))
    }

    #expect(try slowdown(first, child)?.members == [first.key, child.key])
    #expect(try slowdown(first, child, second) == nil)
  }

  /// The part of an application that does the work is often one that macOS has started for it, so
  /// it does not hang below its main process.
  static let service = ProcessRecord.make(
    73, path: "/Applications/Example Browser.app/Contents/XPCServices/Sync")

  func proposed(forGroupOf process: ProcessRecord, in scene: VerdictScene) throws -> Slowdown? {
    let look = scene.look
    let group = try #require(look.groups.first { $0.processes.contains(process.key) })
    return look.proposer.slowdown(of: .group(group.id))
  }

  @Test func `an application is slowed down with what macOS has started for it`() throws {
    let browser = VerdictScene.browser
    let helper = ProposalOfGroupTests.helper
    let foreign = ProcessRecord.make(
      74, path: "/Applications/Example Browser.app/Contents/Library/Updater", user: 0)
    let scene = VerdictScene(processes: [Self.service, foreign, helper, browser])

    let slowdown = try #require(try proposed(forGroupOf: browser, in: scene))

    #expect(slowdown.root == browser.key)
    #expect(Set(slowdown.members) == [browser.key, helper.key, Self.service.key])
  }

  /// macOS starts such a part again whenever the application needs it, and then it is not slow.
  @Test func `what macOS has started again for a slow application is slowed down by itself`() throws
  {
    let scene = VerdictScene(processes: [
      VerdictScene.browser, ProposalOfGroupTests.helper, Self.service,
    ]).with { $0.slowed = [VerdictScene.browser.key, ProposalOfGroupTests.helper.key] }

    let slowdown = try #require(try proposed(forGroupOf: Self.service, in: scene))

    #expect(slowdown.root == Self.service.key)
    #expect(slowdown.members == [Self.service.key])
  }

  /// A part of it says nothing about the whole.
  @Test func `nothing of an application is slowed down when its main process has to stay`() throws {
    let scene = VerdictScene(processes: [VerdictScene.browser, Self.service]).with {
      $0.protected = [VerdictScene.browser.pid]
    }

    #expect(try proposed(forGroupOf: VerdictScene.browser, in: scene) == nil)
  }

  /// Quitting the application would stop the machine. It is the machine that keeps the Mac busy.
  @Test func `a virtual machine is slowed down itself, and not the application it belongs to`()
    throws
  {
    let docker = ProcessRecord.make(
      500, path: "/Applications/Docker.app/Contents/MacOS/Docker Desktop")
    let machine = BelongingTests.machine
    let look = VerdictScene(
      processes: [docker, machine],
      inducedLoad: [
        BelongingTests.load(.virtualMachine(tool: "Docker Desktop"), of: "Docker Desktop", machine)
      ]
    ).look
    let group = try #require(look.groups.first { $0.processes.contains(machine.key) })

    let slowdown = try #require(look.proposer.slowdown(of: .group(group.id)))

    #expect(slowdown.members == [machine.key])
    #expect(slowdown.name == "Docker Desktop")
  }

  @Test func `nobody can slow down one process without what it has started`() {
    let subject = CleanupSubject.process(Self.script.key, withWhatItStarted: false)

    #expect(Self.building.look.proposer.slowdown(of: subject) == nil)
  }
}
