import AAMCore
import Foundation
import Testing

/// What has to hold before a rule ends something. Each case starts from a Mac on which all of it
/// does, and changes one thing.
struct AutomaticCleanupConditionsTests {
  typealias Scene = VerdictScene
  typealias Obstacle = AutomaticCleanup.Obstacle
  typealias Mac = WatchedMac

  static let halfAnHour = Duration.seconds(1800)

  /// One thing that is not as it should be.
  struct Case: Sendable, CustomTestStringConvertible {
    let testDescription: String
    /// Whom the rule leaves because of it.
    let pid: Int32
    let expected: [Obstacle]
    let mac: @Sendable () -> Mac
    /// What happens a minute before the rule would take it.
    let late: @Sendable (inout Mac) -> Void

    init(
      _ description: String, _ expected: Obstacle, pid: Int32 = 200,
      late: @escaping @Sendable (inout Mac) -> Void = { _ in },
      in mac: @escaping @Sendable () -> Mac
    ) {
      testDescription = description
      self.pid = pid
      self.expected = [expected]
      self.mac = mac
      self.late = late
    }

    /// The Mac on which everything holds, with something changed from the beginning.
    init(
      _ description: String, _ expected: Obstacle, _ change: @escaping @Sendable (inout Mac) -> Void
    ) {
      self.init(description, expected) { Mac.leftover.with(change) }
    }
  }

  // MARK: Everything holds

  @Test func `what a Session left behind ends once it has done nothing for half an hour`() throws {
    var mac = Mac.leftover

    let before = mac.rest(minutes: 29)
    #expect(before.order == nil)
    #expect(
      before.obstacles(to: 200) == [.quiet(for: .seconds(29 * 60), of: Self.halfAnHour)])

    let judgement = mac.rest(minutes: 1)
    let order = try #require(judgement.order)
    #expect(order.takenAt == mac.now)
    #expect(order.targets.map(\.pid) == [200])
    #expect(order.findings.mapValues { $0.map(\.title) } == [.leftovers: ["import.mjs"]])
    #expect(judgement.held.isEmpty)
    #expect(judgement.pause == nil)
  }

  @Test func `a dev server ends once nobody has used it for eight hours`() {
    var mac = Mac.devServer

    #expect(mac.rest(minutes: 8 * 60 - 1).order == nil)

    let order = mac.rest(minutes: 1).order
    #expect(order?.targets.map(\.pid) == [210])
    #expect(order?.findings.mapValues { $0.map(\.title) } == [.idleDevServers: ["dev.mjs"]])
  }

  /// Each case below starts from there, so what it changes is what stops the rule.
  @Test func `what a leftover has started ends with it`() {
    var mac = Mac.leftover.with { $0.processes.append(Self.child()) }

    #expect(mac.rest(minutes: 30).ending == [200, 201])
  }

  // MARK: One thing does not

  static func child(
    path: String = "/opt/bin/worker", user: UInt32 = 501, zombie: Bool = false,
    markers: [String: String] = [:]
  ) -> ProcessRecord {
    .make(
      201, parent: 200, path: path, cwd: Scene.storefront, user: user, zombie: zombie,
      markers: markers)
  }

  static let limiter = Session.make(
    "b", root: child(path: "/opt/bin/claude"), project: Scene.storefront, title: "Rate limiter",
    markers: ["ID": ["b"]])

  /// The leftover as another program.
  static func left(
    _ path: String, _ arguments: String..., inDock: Bool = false, listed: Bool = false,
    terminal: Bool = false, parent: Int32 = 1, markers: [String: String] = Scene.markerOfGone
  ) -> ProcessRecord {
    .make(
      200, parent: parent, path: path, arguments: arguments, cwd: Scene.storefront,
      terminal: terminal, markers: markers, inDock: inDock, listed: listed)
  }

  static func whatRuns(_ process: ProcessRecord) -> @Sendable (inout Mac) -> Void {
    { $0.processes = [process] }
  }

  /// It must be the person's own, and the planner must be able to end all of it.
  static let whoMayBeEnded: [Case] = [
    Case("something in it belongs to another user", .hasToStay(.notYours)) {
      $0.processes.append(child(user: 0))
    },
    Case("the app runs in it", .hasToStay(.protected)) { $0.protected = [200] },
    Case("something in it has ended and nobody has collected it", .hasToStay(.zombie)) {
      $0.processes.append(child(zombie: true))
    },
  ]

  static let whoseItIs: [Case] = [
    Case("a Session was opened in it", .openSession(title: "Rate limiter")) {
      $0.processes.append(child(path: "/opt/bin/claude"))
      $0.sessions = [limiter]
    },
    Case(
      "the Session that started it is open", .openSession(title: "Checkout redesign"), pid: 210
    ) {
      // A leftover of an open Session is none. A server a person is told about is watched.
      let live = Scene.session(.idle, active: 5)
      return Mac.devServer.with {
        $0.processes =
          live.processes + [
            .make(
              210, path: Mac.node, arguments: ["node", "scripts/dev.mjs"], markers: ["ID": "a"])
          ]
        $0.sessions = live.sessions
      }
    },
    // The rules for Stale never find anything in there. This is what holds if they ever did.
    Case("an engine runs it", .engine(title: "OpenCode service")) {
      let engine = ProcessRecord.make(50, path: "/opt/bin/opencode", arguments: RandomMac.service)
      $0.given = Scene.leftBehind(Mac.script).with { $0.idle[200] = nil }.findings
      $0.processes = [engine, left(Mac.node, "node", "jobs/import.mjs", parent: 50)]
      $0.engines = [Engine(root: engine.key, harness: .openCode, comesBack: true)]
    },
    Case("an engine hands on the same marker, so it may be of that", .ownerUnknown) {
      $0.startEngine(marked: Scene.markerOfGone)
    },
    // Somebody has gone on with that Session for a while, and everything with its marker was its.
    Case("an engine hands on the same marker, and it was seen in that Session", .ownerUnknown) {
      $0.startEngine(marked: Scene.markerOfGone)
      $0.memory.lineage[Mac.script.key] = Memory.Lineage(
        session: Scene.gone, project: Project(root: Scene.storefront))
    },
    Case(
      "nobody saw the Session that started it", .unseenSession,
      whatRuns(left(Mac.node, "node", "jobs/import.mjs", markers: ["ID": "unseen"]))),
    Case("nobody can tell whether the Session a part of it was seen in is over", .ownerUnknown) {
      $0.processes.append(child())
      $0.memory.lineage[child().key] = Memory.Lineage(
        session: SessionID(harness: .claudeCode, value: "other"),
        project: Project(root: Scene.storefront))
      $0.unknownMarkers = ["ID": ["other"]]
    },
  ]

  static let testBrowser =
    "/Users/me/Library/Caches/ms-playwright/chromium-1/chrome-mac/Chromium.app/Contents/MacOS"
    + "/Chromium"

  static let whatItIs: [Case] = [
    Case(
      "it is an application, wherever that lies", .application(name: "Preview"),
      whatRuns(left("/work/storefront/build/Preview.app/Contents/MacOS/Preview"))),
    Case("an application has started it", .application(name: "Preview")) {
      $0.processes = [
        .make(60, path: "/work/storefront/build/Preview.app/Contents/MacOS/Preview"),
        left(Mac.node, "node", "jobs/import.mjs", parent: 60),
      ]
    },
    Case("something with an icon in the Dock has started it", .application(name: "node")) {
      $0.processes = [
        .make(60, path: Mac.node, inDock: true),
        left(Mac.node, "node", "jobs/import.mjs", parent: 60),
      ]
    },
    // A person sees that one. Nobody sees most of them, and macOS lists them all the same.
    Case("a test browser with a window has started it", .application(name: "Playwright browser")) {
      $0.processes = [
        .make(60, path: testBrowser, inDock: true),
        left(Mac.node, "node", "jobs/import.mjs", parent: 60),
      ]
    },
    Case(
      "it has an icon in the Dock", .dockIcon,
      whatRuns(left(Mac.node, "node", "jobs/import.mjs", inDock: true))),
    // It may wait for a key to be pressed anywhere, or have a menu that a person uses.
    Case(
      "macOS lists it among the running applications", .listedAsApplication,
      whatRuns(left("/work/storefront/.build/debug/Clock", listed: true))),
    Case("something macOS lists there has started it", .application(name: "Clock")) {
      $0.processes = [
        .make(60, path: "/work/storefront/.build/debug/Clock", listed: true),
        left(Mac.node, "node", "jobs/import.mjs", parent: 60),
      ]
    },
    Case("it is a database", .kind(.database), whatRuns(left("/opt/bin/postgres"))),
    Case("it is a broker", .kind(.database), whatRuns(left("/opt/bin/nats-server"))),
    Case(
      "it holds keys", .onlyInMemory,
      whatRuns(left("/usr/bin/ssh-agent", "ssh-agent", "-s"))),
    Case(
      "it holds the keys of GnuPG", .onlyInMemory,
      whatRuns(left("/opt/bin/gpg-agent", "gpg-agent", "--daemon"))),
    Case(
      "it keeps terminals", .onlyInMemory,
      whatRuns(left("/opt/bin/tmux", "tmux", "new-session", "-d"))),
    Case(
      "it keeps terminals in the older way", .onlyInMemory,
      whatRuns(left("/usr/bin/screen", "SCREEN", "-dmS", "example"))),
    Case(
      "it has the version in its name", .onlyInMemory,
      whatRuns(left("/opt/bin/screen-5.0.4", "SCREEN", "-dmS", "example"))),
    Case(
      "it runs the code of a notebook", .onlyInMemory,
      whatRuns(left("/opt/bin/python3", "python3", "-m", "ipykernel_launcher", "-f", "k.json"))),
    Case(
      "it runs the code of one in another language", .onlyInMemory,
      whatRuns(left("/opt/bin/deno", "deno", "jupyter", "--conn", "/work/kernel-1.json"))),
    Case(
      "it runs a container", .kind(.container), whatRuns(left("/opt/bin/docker", "docker", "run"))),
    Case("it is a virtual machine", .kind(.virtualMachine), whatRuns(left("/opt/bin/vfkit"))),
    Case(
      "it is a simulator", .kind(.simulator),
      whatRuns(left("/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd"))),
    Case(
      "it is a Harness, so it may be a Session nobody can see", .harness(name: "Codex"),
      whatRuns(left("/opt/bin/codex", "codex", "exec"))),
    Case(
      "it runs in a terminal", .terminal,
      whatRuns(left(Mac.node, "node", "jobs/import.mjs", terminal: true))),
  ]

  /// What still runs above it, and has not been left behind.
  static func below(_ path: String, _ arguments: String...) -> @Sendable (inout Mac) -> Void {
    {
      $0.processes = [
        .make(60, path: path, arguments: arguments, cwd: Scene.storefront),
        left(Mac.node, "node", "jobs/import.mjs", parent: 60),
      ]
    }
  }

  /// Whoever has started it may start it again, stop what runs beside it, or go on with the next
  /// command.
  static let whoStartedIt: [Case] = [
    Case(
      "a tool that looks after it still runs", .starter(name: "make", isShell: false),
      below("/usr/bin/make", "make", "dev")),
    Case(
      "a package runner still runs", .starter(name: "npm run import", isShell: false),
      below(Mac.node, "npm run import")),
    Case(
      "a shell still runs", .starter(name: "zsh", isShell: true), below("/bin/zsh", "-zsh")),
    Case(
      "the shell of Windows still runs", .starter(name: "PowerShell", isShell: true),
      below("/opt/bin/pwsh", "pwsh", "-NoLogo")),
    Case(
      "the script that started it still runs",
      .starter(name: "storefront/start.sh", isShell: true),
      below("/bin/bash", "bash", "start.sh")),
    // The rules for Stale count it where that one belongs. This is what holds if they ever did not.
    Case("the one it works for still runs", .starter(name: "viewer.mjs", isShell: false)) {
      $0.given = Scene.leftBehind(Mac.script).findings
      $0.processes.append(.make(60, path: Mac.node, arguments: ["node", "tools/viewer.mjs"]))
      $0.parents = [200: 60]
    },
    // The one right above it is what a person has to look at.
    Case("two of them still run", .starter(name: "concurrently", isShell: false)) {
      $0.processes = [
        .make(60, path: "/bin/zsh", arguments: ["zsh"]),
        .make(
          61, parent: 60, path: Mac.node, arguments: ["node", "node_modules/.bin/concurrently"]),
        left(Mac.node, "node", "jobs/import.mjs", parent: 61),
      ]
    },
  ]

  static func waitingScript(
    _ path: String, _ arguments: String...
  ) -> @Sendable (inout Mac) -> Void {
    {
      $0.processes = [
        left("/bin/zsh", "zsh", "jobs/nightly.sh"),
        .make(201, parent: 200, path: path, arguments: arguments, cwd: Scene.storefront),
      ]
    }
  }

  static let whatItDoes: [Case] = [
    Case("a person wants it to rest for longer", .quiet(for: halfAnHour, of: .seconds(3600))) {
      $0.rules.leftoversAfter = .seconds(3600)
    },
    // Both have rested for as long, and the server has to rest for longer.
    Case(
      "it is connected with something that has to stay for now",
      .connected("dev.mjs is connected to it", isWorking: false)
    ) {
      $0.processes.append(Mac.server)
      $0.connect(200, to: 210)
    },
    // As in `server | tee server.log`, where a terminal shows what comes out of it.
    Case("something reads what it writes", .connected("tee is connected to it", isWorking: false)) {
      $0.processes.append(.make(90, path: "/usr/bin/tee", terminal: true))
      $0.sockets = .piping([(from: 200, to: 90)])
    },
    Case("somebody has suspended it", .suspended) { $0.suspended = [200] },
    Case("somebody has suspended a part of it", .suspended) {
      $0.processes.append(child())
      $0.suspended = [201]
    },
    Case("a script in it waits", .waits, waitingScript("/bin/sleep", "sleep", "3600")),
    Case(
      "a script in it waits with the tool of GNU", .waits,
      waitingScript("/opt/bin/gsleep", "gsleep", "1h")),
    Case("nobody can tell who sends to it", .datagramPort(1900)) {
      $0.sockets = SocketTable(datagramPorts: [DatagramPort(pid: 200, port: 1900)])
    },
  ]

  static let whatAPersonSays: [Case] = [
    Case("a person has chosen to keep it", .kept) { $0.kept = [Mac.script.key] },
    Case("the app would not offer it to a person", .notOffered) { $0.offer = .nothing },
  ]

  static let whatTheMacDid: [Case] = [
    Case(
      "the Mac has just woken up", .newlyWatched(for: .seconds(60), afterSleep: true),
      late: { $0.look(after: 0.001, asleep: 3600) }, in: { Mac.leftover })
  ]

  static let cases: [Case] = [
    whoMayBeEnded, whoseItIs, whatItIs, whoStartedIt, whatItDoes, whatAPersonSays, whatTheMacDid,
  ].flatMap { $0 }

  @Test(arguments: cases)
  func `one thing alone is enough for a rule to leave it`(row: Case) {
    var mac = row.mac()
    let needed: Double = row.pid == 210 ? 8 * 60 : 30

    let early = mac.rest(minutes: needed - 1)
    row.late(&mac)
    let judgement = mac.rest(minutes: 1)

    #expect(early.order == nil)
    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: row.pid) == row.expected)
  }

  /// Where somebody may need it at any time, and nobody would see that. How long it has rested says
  /// nothing about it then.
  static let mayBeNeeded = cases.filter { row in
    switch row.expected.first {
    case .openSession, .engine, .ownerUnknown, .datagramPort, .suspended, .waits: true
    default: false
    }
  }

  @Test(arguments: mayBeNeeded)
  func `nobody is told how long something has rested that may be needed at any time`(row: Case) {
    var mac = row.mac()

    #expect(mac.rest(minutes: 15).obstacles(to: row.pid) == row.expected)
  }

  /// Somebody may have an editor open in there, and to look at that they need not touch anything.
  @Test(arguments: VerdictRulesTests.terminalServers)
  func `whatever keeps terminals open is left to a person`(server: ProcessRecord) {
    var mac = Mac.leftover.with { $0.processes = [server] }

    let judgement = mac.rest(minutes: 30)

    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.onlyInMemory])
  }

  /// What it shows is saved in files, and its own kernels are found by themselves.
  @Test func `what only shows notebooks is a leftover like any other`() {
    var mac = WatchedMac(Self.left("/opt/bin/python3", "python3", "-m", "jupyter", "lab"))

    #expect(mac.rest(minutes: 30).ending == [200])
  }

  /// Whoever it would wake is gone.
  @Test(arguments: ["/bin/sleep", "/opt/bin/gsleep"])
  func `a sleep that nobody waits for is a leftover like any other`(path: String) {
    var mac = WatchedMac(Self.left(path, "sleep", "86400"))

    #expect(mac.rest(minutes: 30).ending == [200])
  }

  /// Multicast DNS is how programs find each other. Every browser listens for that.
  @Test func `the port everybody announces himself on is no reason to leave it`() {
    var mac = Mac.leftover.with {
      $0.sockets = SocketTable(datagramPorts: [DatagramPort(pid: 200, port: 5353)])
    }

    #expect(mac.rest(minutes: 30).ending == [200])
  }
}
