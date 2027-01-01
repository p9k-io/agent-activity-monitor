import AAMCore
import Foundation
import Testing

/// What a Verdict says besides its reason: what is gone afterwards, and what settles the matter
/// better than ending a process does.
struct VerdictDetailsTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  // MARK: What is lost

  /// No command brings back what a person has begun to write.
  static let unsent = "What was typed there and not sent may be lost."
  static let closes = "The Session closes. Its Resume command reopens it. " + unsent

  @Test func `closing a Session says how to get it back, when there is a way`() {
    let scene = Scene.session(.idle, active: 2, Rules.importJob)

    #expect(scene.verdict(of: 100)?.lost == Self.closes)
    // Without this one the Session goes on.
    #expect(scene.verdict(of: 200)?.lost == nil)
    let another = scene.with { $0.sessions = [.make("a", root: Scene.window)] }
    #expect(another.verdict(of: 100)?.lost == "The Session closes. " + Self.unsent)
  }

  @Test func `every process of an Idle session says what becomes of the Session`() {
    let scene = Scene.session(.idle, active: 30, Rules.importJob)

    #expect([100, 200].map { scene.verdict(of: $0)?.lost } == [Self.closes, Self.closes])
  }

  /// The Session and another one right next to it.
  static let twoSessions = Scene.session(
    .idle, active: 2, .make(300, parent: 90, path: "/opt/bin/codex")
  ).with {
    $0.sessions.append(
      .make("b", root: .make(300, path: "/opt/bin/codex"), harness: .codex, title: "Rate limiter"))
  }

  /// A person can have switched that off in iTerm2.
  @Test func `what Sessions in a server from before run in says that they may end with it`() {
    func lost(_ scene: Scene) -> String? { scene.verdict(of: 80)?.lost }

    #expect(
      lost(Rules.inITerm(.idle))
        == "The Session \"Checkout redesign\" runs in it and may end with it.")
    #expect(
      lost(Rules.inTwoServers(.idle))
        == "The Session \"Rate limiter\" runs in it and ends with it. "
        + "The Session \"Checkout redesign\" runs in it and may end with it.")
    #expect(
      lost(Rules.inTwoServers(.idle, newerBelow: 1)) == "2 Sessions run in it and may end with it.")
    // A window right below iTerm2 that has ended already ends with nothing.
    let closed = ProcessRecord.make(300, parent: 80, path: "claude", zombie: true)
    #expect(
      lost(
        Rules.inITerm(.idle, closed).with {
          $0.sessions = [ProposalAroundSessionsTests.session(.idle, windows: closed)]
        }) == "The Session \"Checkout redesign\" runs in it and may end with it.")
  }

  @Test func `what Sessions run in says that they end with it`() {
    let one = "The Session \"Checkout redesign\" runs in it and ends with it."
    let two = "2 Sessions run in it and end with it."

    #expect(
      [80, 90].map { Scene.session(.idle, active: 2).verdict(of: $0)?.lost } == [one, one])
    #expect([80, 90].map { Self.twoSessions.verdict(of: $0)?.lost } == [two, two])
  }

  @Test func `a Session with another one in it says that both close`() {
    let scene = Self.twoSessions.with {
      $0.processes[3] = .make(300, parent: 100, path: "/opt/bin/codex")
    }

    #expect(
      scene.verdict(of: 100)?.lost
        == Self.closes + " The Session \"Rate limiter\" runs in it and ends with it.")
  }

  @Test func `a Session with a second window of its own in it closes once`() {
    let scene = Rules.secondWindow(.make(300, parent: 100, path: "/opt/bin/claude"))

    #expect(scene.verdict(of: 100)?.lost == "The Session closes. " + Self.unsent)
    // It goes on in the first one.
    #expect(scene.verdict(of: 300)?.lost?.contains("closes") == false)
  }

  @Test func `anything else says what the catalogue knows about it`() {
    #expect(
      BelongingTests.machine(of: nil).verdict(of: 200)?.lost == "Everything that runs in it stops.")
    #expect(Scene(processes: [Rules.example]).verdict(of: 200)?.lost == nil)
  }

  /// It stands right below the reason, and that can be that something else starts it again.
  @Test(arguments: [
    (["node", "/work/storefront/node_modules/.bin/vite"], "What it serves"),
    (["python3", "/opt/bin/gunicorn", "shop.wsgi"], "The application"),
  ])
  func `a server stops working until it is started again, whoever does that`(
    arguments: [String], what: String
  ) {
    let verdict = Scene(processes: [
      Rules.pm2, .make(200, parent: 60, path: "/opt/bin/" + arguments[0], arguments: arguments),
    ]).verdict(of: 200)

    #expect(verdict?.reason == "PM2 starts it again.")
    #expect(verdict?.lost == "\(what) stops working until it is started again.")
  }

  // MARK: What settles it better

  static let switchOff =
    "launchctl bootout gui/$(id -u)/'com.example.sync'; "
    + "launchctl disable gui/$(id -u)/'com.example.sync'"

  @Test(arguments: [
    Scene.item(), Scene.item(restart: .afterCrash), Scene.item(restart: .never),
    Scene.item(restart: .never, every: 600),
  ])
  func `a background item is switched off, whatever part of it a person looks at`(
    launch: LaunchState
  ) {
    let scene = Scene(
      processes: [Rules.example, .make(201, parent: 200, path: "/opt/bin/worker")], launch: launch)

    #expect([200, 201].map { scene.verdict(of: $0)?.command } == [Self.switchOff, Self.switchOff])
  }

  @Test func `nothing in a Session is a reason to switch off its terminal server`() {
    let window = ProcessRecord.make(
      100, parent: 50, path: "/opt/bin/claude", cwd: Scene.storefront, terminal: true)
    let scene = Scene.session(
      .idle, active: 2, Rules.importJob, .make(50, path: "/opt/homebrew/bin/tmux")
    ).with {
      $0.processes[2] = window
      $0.launch = Scene.item(pid: 50, restart: .never)
    }

    #expect([50, 100, 200].map { scene.verdict(of: $0)?.command } == [Self.switchOff, nil, nil])
  }

  @Test func `nor is a tool of a Session to switch off the engine it runs in`() {
    let tool = ProcessRecord.make(210, parent: 200, path: "/opt/bin/worker")
    let scene = Rules.engine(runs: 1, tool, .make(220, parent: 200, path: "/opt/bin/files-mcp"))
      .with {
        $0.sessions[0] = .make(
          "ses0", root: Rules.opencode, harness: .openCode, state: .idle,
          lastActivity: Scene.ago(hours: 1), ownsRoot: false, branches: [tool],
          engines: [Rules.opencode])
        $0.launch = Scene.item()
      }

    #expect(
      [200, 210, 220].map { scene.verdict(of: $0)?.command }
        == [Self.switchOff, nil, Self.switchOff])
    #expect([200, 210].map { scene.profile(of: $0)?.launchItem == nil } == [false, true])
  }

  @Test func `a Session that a scheduled item starts is switched off with it`() {
    let scene = Scene.session(.working, .make(50, path: "/bin/sh")).with {
      $0.processes[2] = .make(100, parent: 50, path: "/opt/bin/claude", cwd: Scene.storefront)
      $0.launch = Scene.item(pid: 50, restart: .never, every: 600)
    }

    #expect([50, 100].map { scene.verdict(of: $0)?.command } == [Self.switchOff, Self.switchOff])
    #expect(scene.profile(of: 100)?.launchItem?.label == "com.example.sync")
  }

  /// Whoever ends the Session would have to do so again and again.
  @Test(arguments: [
    Rules.unattended(Scene.item(pid: 100), Rules.importJob),
    Rules.unattended(Scene.item(pid: 50), by: true, Rules.importJob),
    // It carries the marker of the Session, and is an item of its own.
    Scene.session(.idle, active: 30, .make(200, path: "/opt/bin/worker", markers: ["ID": "a"]))
      .with { $0.launch = Scene.item() },
  ])
  func `an Idle session that launchd would start again has the command as well`(scene: Scene) {
    #expect(
      [100, 200].map { scene.verdict(of: $0)?.command } == [Self.switchOff, Self.switchOff])
  }

  @Test func `there is none to switch off what macOS runs, although it may start it again`() {
    let cron = LaunchState(
      readAt: Scene.now,
      system: .init(
        labelByPID: [50: "com.vix.cron"],
        items: [
          "com.vix.cron": LaunchItem(
            label: "com.vix.cron", file: "/System/Library/LaunchDaemons/com.vix.cron.plist",
            program: "/usr/sbin/cron", restart: .onCondition, isApple: true, isSystemWide: true)
        ]))
    let verdict = Rules.unattended(cron, by: true).verdict(of: 100)

    #expect(
      verdict?.reason
        == "No activity for 1d 6h, but it belongs to a background item, which may start it again: "
        + "com.vix.cron.")
    #expect(verdict?.command == nil)
  }

  /// The command that stops PM2 would stop everything else that runs in it as well. What PM2 and
  /// supervisord call a program nobody can see from outside.
  @Test(arguments: [
    (Rules.pm2, "pm2 kill", "pm2 stop <name>"),
    (Rules.supervisord, "supervisorctl shutdown", "supervisorctl stop <name>"),
    (Rules.forever, "forever stopall", "forever stop 200"),
  ])
  func `what a process manager runs is stopped by that, whether it is Stale or not`(
    manager: ProcessRecord, itself: String, only: String
  ) {
    let stale = Scene.leftBehind(manager, Rules.managed(by: 60))

    #expect([60, 200].map { stale.verdict(of: $0)?.command } == [itself, only])
    #expect(
      [60, 200].map { Rules.managed(in: manager).verdict(of: $0)?.command } == [itself, only])
    // It would come back even after its own tool has stopped it.
    let gradle = ProcessRecord.make(
      200, parent: 60, path: Rules.gradle.executablePath, arguments: Rules.gradle.arguments)
    #expect(Scene(processes: [manager, gradle]).verdict(of: 200)?.command == only)
  }

  /// forever knows the identifier of what it has started itself.
  @Test func `what forever runs through a package manager is stopped by the number of that`() {
    let scene = Rules.throughNPM(Rules.forever)

    #expect(
      [61, 62, 200].map { scene.verdict(of: $0)?.command }
        == ["forever stop 61", "forever stop 61", "forever stop 61"])
    let stale = scene.with {
      $0.processes[3] = Rules.managed(by: 62)
      $0.memory = Scene.leftBehind().memory
    }
    #expect(stale.verdict(of: 200)?.kind == .yourCall)
    #expect(stale.verdict(of: 200)?.command == "forever stop 61")
  }

  @Test func `what PM2 runs is stopped by PM2, although launchd runs that`() {
    let scene = Rules.managed(in: Rules.pm2).with { $0.launch = Scene.item(pid: 60) }

    #expect(
      [60, 200].map { scene.verdict(of: $0)?.command } == [Self.switchOff, "pm2 stop <name>"])
  }

  @Test func `one that a person keeps has the command as well`() {
    let scene = Rules.managed(in: Rules.pm2)
    let kept = scene.with { $0.kept = Rules.keeping($0.processes[1]) }

    #expect(kept.verdict(of: 200)?.reason == "You chose to keep it.")
    #expect(kept.verdict(of: 200)?.command == "pm2 stop <name>")
  }

  /// A machine of Colima, the process that holds it, and one that holds another.
  static let colima: Scene = {
    let machine = BelongingTests.machine
    let holder = AttributorHolderTests.hostagent()
    return Scene(
      processes: [
        machine, holder,
        .make(220, path: "/opt/homebrew/bin/limactl", arguments: ["limactl", "hostagent"]),
      ], parents: [200: 210],
      inducedLoad: [
        InducedLoad(
          id: "virtual-machine:200", kind: .virtualMachine(tool: "Colima"), title: "",
          program: Program(name: "Colima", recordedName: "Colima"), processes: [machine.key],
          holder: holder.key, stopCommand: "colima stop")
      ])
  }()

  @Test func `a virtual machine is stopped by its tool, and so is what holds it`() {
    #expect(
      [200, 210, 220].map { Self.colima.verdict(of: $0)?.command }
        == ["colima stop", "colima stop", nil])
  }

  @Test func `one that launchd keeps running is switched off, or it would come back`() {
    let scene = Self.colima.with { $0.launch = Scene.item(pid: 210) }

    #expect([200, 210].map { scene.verdict(of: $0)?.command } == [Self.switchOff, Self.switchOff])
  }

  @Test
  func `an item with a label that a terminal would not show has no command, nor has its tool`() {
    let scene = Rules.on(Scene.item("com.example\u{1b}sync"), Rules.gradle)

    #expect(scene.profile(of: 200)?.launchItem != nil)
    // The one of the tool would not help. launchd would start it again.
    #expect(scene.verdict(of: 200)?.command == nil)
  }

  @Test func `a tool that has a command to end it says which`() {
    #expect(Scene(processes: [Rules.gradle]).verdict(of: 200)?.command == "gradle --stop")
    #expect(Scene(processes: [Rules.example]).verdict(of: 200)?.command == nil)
  }

  @Test func `a finding says it once for all its processes, as its first one does`() {
    let left = ProcessRecord.make(
      200, path: Rules.gradle.executablePath, arguments: Rules.gradle.arguments,
      markers: Scene.markerOfGone)
    let scene = Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker"))

    #expect(scene.verdict(of: 200)?.command == "gradle --stop")
    #expect(scene.verdict(of: 201) == scene.verdict(of: 200))
  }

  @Test(arguments: Rules.untouchable.filter { $0.kind == .leaveIt })
  func `what must not be ended says nothing about ending it`(row: Rules.Case) {
    let verdict = row.scene.with { $0.launch = Scene.item(pid: row.pid) }.verdict(of: row.pid)

    #expect(verdict?.kind == .leaveIt)
    #expect(verdict?.lost == nil)
    #expect(verdict?.command == nil)
  }
}
