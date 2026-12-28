import AAMCore
import Foundation

/// The cases for what is Stale and can go, and for what was chosen to be kept.
extension VerdictRulesTests {
  static let dev = ["node", "scripts/dev.mjs"]
  /// A dev server and a browser that a Session which has ended left behind.
  static let leftServer = ProcessRecord.make(
    200, path: node, arguments: dev, cwd: Scene.storefront, markers: ofGone)
  static let leftBrowser = ProcessRecord.make(
    210, path: "/opt/cache/ms-playwright/chromium-1/chrome-headless-shell", markers: ofGone)
  /// A dev server that a Session runs in its tree.
  static let server = ProcessRecord.make(
    200, parent: 100, path: node, arguments: dev, cwd: Scene.storefront)
  static let gradle = ProcessRecord.make(
    200, path: "/opt/jdk/bin/java",
    arguments: ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "9.2"])
  /// The first process of a simulator, started in the folder of a Project.
  static let simulator = ProcessRecord.make(
    200, path: "/Library/Developer/CoreSimulator/Volumes/example/launchd_sim",
    cwd: Scene.storefront)
  static let inSimulator = LaunchState(
    readAt: Scene.now,
    person: .init(labelByPID: [200: "com.apple.CoreSimulator.SimDevice.AAAAAAAA"]))
  static let tsserver = [
    "node", Scene.storefront + "/node_modules/typescript/lib/tsserver.js",
  ]
  /// A program of macOS that a Session has started. Its environment cannot be read, so it is known
  /// only from the time the Session ran.
  static let leftService = Scene.leftBehind(service).with {
    $0.memory.lineage[service.key] = Memory.Lineage(
      session: Scene.gone, project: Project(root: Scene.storefront))
  }
  static let leftOneStillWorking = Scene.leftBehind(left).with {
    $0.idle[200] = .busy(since: Scene.ago(hours: 5))
  }

  /// A Session nobody touched for a day, and two more windows of Claude Code below its own.
  static let withTwoWindows = Scene.session(
    .idle, active: 30, .make(200, parent: 100, path: "/opt/bin/claude"),
    .make(210, parent: 100, path: "/opt/bin/claude"))

  /// Somebody saw it work this long ago, and not since.
  static func seen(minutes: Double) -> IdleTime {
    .idle(since: Scene.ago(minutes: minutes), exactly: true)
  }

  /// A window of OpenCode, last active so many hours ago, that may show another conversation by now.
  static func mayShow(
    _ title: String?, active hours: Double, _ more: ProcessRecord...
  ) -> Scene {
    Scene(
      processes: [Scene.terminal, Scene.shell, Scene.window] + more,
      sessions: [
        .make(
          "a", root: Scene.window, harness: .openCode, project: Scene.storefront,
          title: "Checkout redesign", lastActivity: Scene.ago(hours: hours),
          mayShow: OtherConversation(
            id: SessionID(harness: .openCode, value: "b"), title: title))
      ], idle: [100: .idle(since: Scene.ago(hours: hours), exactly: true)])
  }

  /// A Session nobody touched for a day, in a terminal server that launchd keeps running.
  static let inTerminalServer: Scene = {
    let tmux = ProcessRecord.make(
      50, path: "/opt/homebrew/bin/tmux", arguments: ["tmux", "new-session"])
    let window = ProcessRecord.make(
      200, parent: 50, path: "/opt/bin/claude", cwd: Scene.storefront, terminal: true)
    return Scene(
      processes: [tmux, window],
      sessions: [
        .make(
          "a", root: window, project: Scene.storefront, title: "Checkout redesign",
          lastActivity: Scene.ago(hours: 30))
      ], launch: Scene.item("com.example.terminal", pid: 50))
  }()

  // MARK: Kept, or nothing against it

  static let keptAndStale: [Case] = [
    Case(
      "a leftover that could go and that a person keeps", .yourCall, "You chose to keep it.",
      in: Scene.leftBehind(left).with { $0.kept = keeping(left) }),
    Case(
      "what a leftover that a person keeps has started since", .yourCall, "You chose to keep it.",
      of: 201,
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker")).with {
        $0.kept = keeping(left)
      }),
    Case(
      "a leftover that still works and that a person keeps", .yourCall, "You chose to keep it.",
      in: leftOneStillWorking.with { $0.kept = keeping(left) }),
    Case(
      "a background item that a person keeps", .yourCall, "You chose to keep it.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/example")], launch: Scene.item(),
        kept: keeping(.make(200, path: "/opt/bin/example")))),
    Case(
      "a service of macOS that a person keeps", .yourCall, "You chose to keep it.",
      in: Scene(processes: [service], kept: keeping(service))),
    Case(
      "a server of a working Session that a person keeps", .yourCall, "You chose to keep it.",
      in: Scene.session(.working, server).with { $0.kept = keeping(server) }),
    Case(
      "something in use that a person keeps", .yourCall, "You chose to keep it.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/postgres"), Scene.browser],
        sockets: .connecting([(70, 200)]), kept: keeping(.make(200, path: "/opt/bin/postgres")))),

    Case(
      "what an ended Session left behind", .canGo, "Its Session ended 5h 2m ago.",
      in: .leftBehind(left)),
    Case(
      "one in which a program of root has ended that nobody has collected yet", .canGo,
      "Its Session ended 5h 2m ago.",
      in: .leftBehind(left, .make(201, parent: 200, path: "helper", user: 0, zombie: true))),
    Case(
      "one that has done nothing for ten minutes and not a second longer", .canGo,
      "Its Session ended 5h 2m ago.",
      in: Scene.leftBehind(left).with { $0.idle[200] = seen(minutes: 10) }),
    Case(
      "a shell script that was left behind, although macOS came with the shell", .canGo,
      "Its Session ended 5h 2m ago.",
      in: .leftBehind(
        .make(
          200, path: "/bin/bash", arguments: ["bash", "scripts/watch.sh"], cwd: Scene.storefront,
          markers: ofGone))),
    Case(
      "a program of macOS that a Session has started and left behind", .canGo,
      "Its Session ended 5h 2m ago.",
      in: leftService),
    Case(
      "a language server that was left behind, although an editor would start it again", .canGo,
      "Its Session ended 5h 2m ago.",
      in: .leftBehind(.make(200, path: node, arguments: tsserver, markers: ofGone))),
    Case(
      "a Session nobody touched for more than a day", .canGo, "No activity for 1d 6h.", of: 100,
      in: .session(.idle, active: 30)),
    Case(
      "an application such a Session has open", .canGo, "No activity for 1d 6h.",
      in: .session(
        .idle, active: 30,
        .make(200, parent: 100, path: "/Applications/Example.app/Contents/MacOS/Example"))),
    Case(
      "such a Session in a terminal server that launchd keeps running", .canGo,
      "No activity for 1d 6h.", in: inTerminalServer),
    Case(
      "an idle server in a terminal server that was left behind", .canGo, "No CPU use for 3h 2m.",
      in: withTerminals.with {
        $0.processes.append(
          .make(
            200, parent: 51, path: node, arguments: dev, cwd: Scene.storefront, terminal: true,
            markers: ofGone))
      }),
    Case(
      "a Session nobody touched for a day in a terminal server that was left behind", .canGo,
      "No activity for 1d 6h.",
      in: withTerminals.with {
        $0.processes.append(inTerminalServer.processes[1])
        $0.sessions = inTerminalServer.sessions
      }),
    Case(
      "a leftover that was started from a terminal server", .canGo, "Its Session ended 5h 2m ago.",
      in: .leftBehind(
        .make(50, path: "/opt/bin/tmux", arguments: ["tmux", "new-session"]),
        .make(200, parent: 50, path: "/opt/bin/worker", markers: ofGone))),
    Case(
      "an idle server of a Session that waits for an answer", .canGo, "No CPU use for 3h 2m.",
      in: .session(.waiting, active: 5, server)),
    Case(
      "an idle server in a window that shows one of two conversations, which both rest", .canGo,
      "No CPU use for 3h 2m.", in: mayShow("Fix the login", active: 5, server)),
    Case(
      "a server that somebody started in the terminal of a background item", .canGo,
      "No CPU use for 3h 2m.",
      in: Scene.session(.idle, active: 5).with {
        $0.processes += [
          .make(50, path: "/opt/homebrew/bin/tmux", arguments: ["tmux", "new-session"]),
          .make(
            200, parent: 50, path: node, arguments: dev, cwd: Scene.storefront, terminal: true,
            markers: ["ID": "a"]),
        ]
        $0.launch = Scene.item("com.example.terminal", pid: 50)
      }),
    Case(
      "a build server that waits for the next build", .canGo,
      "No work for 3h 2m, the next build starts it again.", in: Scene(processes: [gradle])),
    Case(
      "a forgotten simulator, although launchd runs it under a label", .canGo,
      "Nothing worked in the Project for 5h 2m.",
      in: Scene.leftBehind(simulator).with { $0.launch = inSimulator }),
    Case(
      "a server whose only client was left behind as well", .canGo, "No CPU use for 3h 2m.",
      in: Scene.leftBehind(leftServer, leftBrowser).with { $0.sockets = .connecting([(210, 200)]) }
    ),
  ]

  static func mcpServer(_ pid: Int32, after seconds: TimeInterval) -> ProcessRecord {
    .make(
      pid, parent: 100, path: node, arguments: ["node", "/opt/tools/files-mcp/server.js"],
      startedAfter: seconds)
  }
}
