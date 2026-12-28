import AAMCore
import Foundation

/// The cases for what comes back by itself, and for the engines.
extension VerdictRulesTests {
  static let service = ProcessRecord.make(200, path: "/usr/libexec/exampled")
  static let example = ProcessRecord.make(200, path: "/opt/bin/example")
  static let sync = "A background item starts it again: com.example.sync."
  static let scheduled = "It is doing its scheduled work right now."
  static let mayBeScheduled = "It belongs to a background item, which may start it again: "
  static let working = "Its Session \"Checkout redesign\" is working."

  static func on(_ launch: LaunchState, _ processes: ProcessRecord...) -> Scene {
    Scene(processes: processes, launch: launch)
  }

  static func busy(hours: Double = 0, minutes: Double = 0) -> IdleTime {
    .busy(since: Scene.ago(hours: hours, minutes: minutes))
  }

  // MARK: Comes back

  static let startedAgain: [Case] = [
    Case(
      "a service of macOS", .comesBack, "macOS starts it again when it needs it.",
      in: Scene(processes: [service])),
    Case(
      "one of which more is known", .comesBack, "macOS starts it again at once.",
      in: Scene(processes: [
        .make(
          200,
          path: "/System/Library/CoreServices/NotificationCenter.app/Contents/MacOS/"
            + "NotificationCenter")
      ])),
    Case(
      "a service of macOS that works and that somebody uses", .comesBack,
      "macOS starts it again when it needs it.",
      in: Scene(
        processes: [service, Scene.browser], idle: [200: busy(hours: 1)],
        sockets: .connecting([(70, 200)]))),
    Case(
      "a service of macOS that launchd keeps running", .comesBack,
      "macOS starts it again when it needs it.",
      in: on(Scene.item("com.apple.exampled", isApple: true), service)),
    Case(
      "a service of macOS that runs on a schedule", .comesBack,
      "macOS starts it again when it needs it.",
      in: on(Scene.item("com.apple.exampled", restart: .never, every: 600, isApple: true), service)
        .with { $0.idle[200] = busy(minutes: 1) }),
    Case(
      "a widget of an application of macOS", .comesBack,
      "macOS starts it again when it needs it.",
      in: Scene(processes: [
        .make(
          200,
          path: "/System/Applications/Calendar.app/Contents/PlugIns/Example.appex/Contents/MacOS/"
            + "Example")
      ])),

    Case("a background item that always runs", .comesBack, sync, in: on(Scene.item(), example)),
    Case(
      "one that has an interval as well and works", .comesBack, sync,
      in: on(Scene.item(every: 600), example).with { $0.idle[200] = busy(minutes: 1) }),
    Case(
      "one that is a server of a Harness", .comesBack, sync,
      in: engine(runs: 2).with { $0.launch = Scene.item() }),
    Case(
      "one that somebody uses", .comesBack, sync,
      in: on(Scene.item(), example, Scene.browser).with { $0.sockets = .connecting([(70, 200)]) }),
    Case(
      "one that lies in an application", .comesBack, sync,
      in: on(
        Scene.item(), .make(200, path: "/Applications/Example.app/Contents/MacOS/example-agent"))),
    Case(
      "a server in the folder of a Project that carries the marker of an ended Session",
      .comesBack, sync, in: Scene.leftBehind(leftServer).with { $0.launch = Scene.item() }),
    Case(
      "the same while it works", .comesBack, sync,
      in: Scene.leftBehind(leftServer).with {
        $0.launch = Scene.item()
        $0.idle[200] = busy(minutes: 1)
      }),

    Case("a server that PM2 runs", .comesBack, "PM2 starts it again.", in: managed(in: pm2)),
    Case(
      "one that supervisord runs", .comesBack, "supervisord starts it again.",
      in: managed(in: supervisord)),
    Case(
      "one that forever runs", .comesBack, "forever starts it again.", in: managed(in: forever)),
    Case(
      "one that PM2 runs through a package manager", .comesBack, "PM2 starts it again.",
      in: throughNPM(pm2)),
    Case(
      "the package manager PM2 runs it through", .comesBack, "PM2 starts it again.", of: 61,
      in: throughNPM(pm2)),
    Case(
      "one that PM2 runs and that somebody uses", .comesBack, "PM2 starts it again.",
      in: managed(in: pm2, Scene.browser).with { $0.sockets = .connecting([(70, 200)]) }),
    Case(
      "one that PM2 runs for a Session that works", .comesBack, "PM2 starts it again.",
      in: Scene.session(
        .working, pm2,
        .make(200, parent: 60, path: node, arguments: dev, markers: ["ID": "a"]))),
    Case(
      "one that somebody has added to the PM2 of a Session that has ended", .comesBack,
      "PM2 starts it again.", of: 210, in: sharedPM2),
    Case(
      "one that PM2 runs while launchd always runs PM2", .comesBack, "PM2 starts it again.",
      in: managed(in: pm2).with { $0.launch = Scene.item(pid: 60) }),
    Case(
      "one that is a server of a Harness and that PM2 runs", .comesBack, "PM2 starts it again.",
      in: engine(
        .make(200, parent: 60, path: "/opt/bin/opencode", arguments: opencode.arguments), runs: 2,
        pm2)),

    Case(
      "a backup in the middle of its scheduled run", .inUse, scheduled,
      in: on(
        Scene.item(restart: .never, every: 600), example,
        .make(201, parent: 200, path: "/usr/bin/rsync")
      ).with { $0.idle[201] = busy(minutes: 1) }),
    Case(
      "a backup that only waits for the network", .inUse, scheduled,
      in: on(Scene.item(restart: .never, every: 600), example).with {
        $0.sockets = .callingOut(200)
      }),
    Case(
      "a quiet part of a scheduled run in which another part works", .inUse, scheduled, of: 201,
      in: on(
        Scene.item(restart: .never, every: 600), example,
        .make(201, parent: 200, path: "/opt/bin/worker"),
        .make(202, parent: 200, path: "/opt/bin/worker")
      ).with { $0.idle[202] = busy(minutes: 1) }),
    Case(
      "a scheduled item when nobody asked who is connected", .inUse,
      "Nobody can tell whether it is doing its scheduled work right now.",
      in: on(Scene.item(restart: .never, every: 600), example).with { $0.sockets = nil }),
    Case(
      "a scheduled item nobody has watched", .inUse,
      "Nobody can tell whether it is doing its scheduled work right now.",
      in: on(Scene.item(restart: .never, every: 600), example).with {
        $0.idle[200] = .notWatched
      }),
    Case(
      "a scheduled item that may have a connection nobody can see", .inUse,
      "Nobody can tell whether it is doing its scheduled work right now.",
      in: on(Scene.item(restart: .never, every: 600), example).with {
        $0.sockets = SocketTable(channelHolders: [200])
      }),
    Case(
      "a scheduled item whose connections cannot be read", .inUse,
      "Nobody can tell whether it is doing its scheduled work right now.",
      in: on(Scene.item(restart: .never, every: 600), example).with {
        $0.sockets = .connecting([], unreadable: [200])
      }),
    Case(
      "a scheduled item the app has only just begun to watch", .inUse,
      "Nobody can tell whether it is doing its scheduled work right now.",
      in: on(Scene.item(restart: .never, every: 600), example).with {
        $0.idle[200] = .idle(since: Scene.ago(minutes: 1), exactly: false)
      }),
    Case(
      "a scheduled item that rests while nobody has collected what has ended in it", .comesBack,
      "A background item starts it again every 10 min: com.example.sync.",
      in: on(
        Scene.item(restart: .never, every: 600), example,
        .make(201, parent: 200, path: "node", zombie: true)
      ).with {
        $0.idle[201] = .notWatched
        $0.sockets = .connecting([], unreadable: [201])
      }),
    Case(
      "a scheduled item that rests", .comesBack,
      "A background item starts it again every 10 min: com.example.sync.",
      in: on(Scene.item(restart: .never, every: 600), example)),
    Case(
      "what a resting scheduled item has started", .comesBack,
      "A background item starts it again every hour: com.example.sync.", of: 201,
      in: on(
        Scene.item(restart: .never, every: 3600), example,
        .make(201, parent: 200, path: "/opt/bin/worker"))),
    Case(
      "one that starts at certain times", .comesBack,
      "A background item starts it again on a schedule: com.example.sync.",
      in: on(Scene.item(restart: .afterCrash, hasSchedule: true), example)),
    Case(
      "a scheduled item in the folder of a Project that works", .inUse, scheduled,
      in: Scene.leftBehind(leftServer).with {
        $0.launch = Scene.item(restart: .never, every: 600)
        $0.idle[200] = busy(minutes: 1)
      }),
    Case(
      "a server of a Harness that runs on a schedule and works", .inUse, scheduled,
      in: engine(runs: 2).with {
        $0.launch = Scene.item(restart: .never, every: 600)
        $0.idle[200] = busy(minutes: 1)
      }),
    Case(
      "a scheduled item in which a Session works", .inUse, scheduled, of: 50,
      in: sessionOnSchedule),
    Case(
      "an idle server of a Session that works on a schedule", .inUse, scheduled,
      in: sessionOnSchedule),
    Case(
      "the updater of an application, which runs on a schedule", .comesBack,
      "A background item starts it again every hour: com.example.sync.",
      in: on(
        Scene.item(restart: .never, every: 3600),
        .make(200, path: "/Applications/Example.app/Contents/MacOS/updater"))),

    Case(
      "a language server", .comesBack, "The editor starts it again.",
      in: Scene(processes: [.make(200, path: "/opt/bin/gopls")])),
    Case(
      "the language server of TypeScript, as an editor starts it", .comesBack,
      "The editor starts it again.",
      in: Scene(processes: [.make(200, path: node, arguments: tsserver)])),
    Case(
      "a language server that works in an idle Session", .comesBack,
      "The editor starts it again.",
      in: Scene.session(.idle, active: 2, .make(200, parent: 100, path: "/opt/bin/gopls")).with {
        $0.idle[200] = busy(minutes: 1)
      }),
    Case(
      "a language server that rests in an idle Session", .comesBack,
      "The editor starts it again.",
      in: .session(.idle, active: 2, .make(200, parent: 100, path: "/opt/bin/gopls"))),
    Case(
      "a page of an application, which macOS runs for it", .comesBack,
      "macOS starts it again when it needs it.",
      in: Scene(
        processes: [webContent],
        inducedLoad: [
          BelongingTests.load(
            .webContent(application: "com.apple.Safari"), of: "Safari", webContent)
        ])),
    Case(
      "a helper that its application starts again", .comesBack, "Unity starts it again.",
      in: Scene(processes: [
        .make(200, path: "/Applications/Unity.app/Contents/Tools/UnityShaderCompiler")
      ])),
    Case(
      "a language server of a background item", .comesBack, "The editor starts it again.",
      in: on(Scene.item(restart: .never), .make(200, path: "/opt/bin/gopls"))),
  ]

  /// A server that nothing says is Stale, and the process manager a person has started it with.
  static func managed(in manager: ProcessRecord, _ more: ProcessRecord...) -> Scene {
    Scene(
      processes: [manager, .make(200, parent: 60, path: node, arguments: ["node", "server.js"])]
        + more)
  }

  /// The same with a script of its package in between.
  static func throughNPM(_ manager: ProcessRecord) -> Scene {
    Scene(processes: [
      manager, .make(61, parent: 60, path: node, arguments: ["npm start"]),
      .make(62, parent: 61, path: "/bin/sh", arguments: ["sh", "-c", "node server.js"]),
      .make(200, parent: 62, path: node, arguments: ["node", "server.js"]),
    ])
  }

  /// A Session that launchd starts every ten minutes, with a server in it that has nothing to do.
  static let sessionOnSchedule = Scene.session(.working, .make(50, path: "/bin/sh"), server).with {
    $0.processes[2] = .make(100, parent: 50, path: "/opt/bin/claude", cwd: Scene.storefront)
    $0.idle[100] = busy(minutes: 1)
    $0.launch = Scene.item(pid: 50, restart: .never, every: 600)
  }

  // MARK: Engines

  static let opencode = ProcessRecord.make(
    200, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--service"])

  /// The shared service of OpenCode with so many Sessions in it, and what else it runs.
  static func engine(
    _ root: ProcessRecord = opencode, runs count: Int, _ more: ProcessRecord...
  ) -> Scene {
    Scene(
      processes: [root, Scene.browser] + more,
      sessions: (0..<count).map {
        .make(
          "ses\($0)", root: root, harness: .openCode, title: "Conversation \($0)",
          state: .working, lastActivity: Scene.now, ownsRoot: false, engines: [root])
      },
      engines: [Engine(root: root.key, harness: .openCode, comesBack: true)])
  }

  /// A Session of another Harness that somebody has started in OpenCode.
  static let guest = ProcessRecord.make(
    201, parent: 200, path: "/opt/bin/claude", cwd: Scene.storefront)
  static let engineWithGuest = engine(runs: 0, guest).with {
    $0.sessions = [
      .make(
        "a", root: guest, project: Scene.storefront, title: "Checkout redesign", state: .working,
        lastActivity: Scene.now)
    ]
  }

  /// A window of OpenCode in a terminal application, which leaves its work to the service.
  static let engineOfWindow = engine(runs: 0, Scene.terminal, Scene.shell, Scene.window).with {
    $0.sessions = [
      .make(
        "a", root: Scene.window, harness: .openCode, project: Scene.storefront,
        title: "Checkout redesign", lastActivity: Scene.now, engines: [opencode])
    ]
  }

  static let engines: [Case] = [
    Case(
      "an engine with Sessions in it", .inUse, "14 Sessions run in it.", in: engine(runs: 14)),
    Case(
      "an engine with one Session in it", .inUse, "The Session \"Conversation 0\" runs in it.",
      in: engine(runs: 1)),
    Case(
      "an engine without a Session", .yourCall, "No Session runs in it right now.",
      in: engine(runs: 0)),
    Case(
      "an engine without a Session that works and that somebody is connected to", .yourCall,
      "No Session runs in it right now.",
      in: engine(runs: 0).with {
        $0.sockets = .connecting([(70, 200)])
        $0.idle[200] = busy(minutes: 1)
      }),
    Case(
      "an engine without a Session of its own in which another one works", .inUse,
      "The Session \"Checkout redesign\" runs in it.", in: engineWithGuest),
    Case(
      "an engine that does the work of a window somewhere else", .inUse,
      "The Session \"Checkout redesign\" runs in it.", in: engineOfWindow),
    Case(
      "an engine that is a part of an application", .inUse,
      "The Session \"Conversation 0\" runs in it.",
      in: engine(
        .make(200, path: "/Applications/OpenCode.app/Contents/MacOS/opencode-cli"), runs: 1)),
    Case(
      "an engine that launchd has started once", .inUse,
      "The Session \"Conversation 0\" runs in it.",
      in: engine(runs: 1).with { $0.launch = Scene.item(restart: .never) }),
    Case(
      "a language server an engine runs for nobody in particular", .inUse,
      "It is part of the OpenCode service, and 2 Sessions run in that.", of: 201,
      in: engine(runs: 2, .make(201, parent: 200, path: "/opt/bin/gopls"))),
    Case(
      "the same when no Session runs in the engine", .yourCall,
      "It is part of the OpenCode service, and no Session runs in that right now.", of: 201,
      in: engine(runs: 0, .make(201, parent: 200, path: "/opt/bin/gopls"))),
  ]
}
