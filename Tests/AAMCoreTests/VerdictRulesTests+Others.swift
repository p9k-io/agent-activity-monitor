import AAMCore
import Foundation

/// The cases for what belongs to a live Session, and for everything no other rule is about.
extension VerdictRulesTests {
  // MARK: Sessions

  static let example3h = "but this has been idle for 3h 2m."
  static let importJob = ProcessRecord.make(
    200, parent: 100, path: node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront)

  static let inSessions: [Case] = [
    Case(
      "an idle server of a working Session", .yourCall,
      "Its Session \"Checkout redesign\" is working, \(example3h)", in: .session(.working, server)),
    Case(
      "one that rested before anybody watched", .yourCall,
      "Its Session \"Checkout redesign\" is working, but this has been idle for at least 3h 2m.",
      in: Scene.session(.working, server).with {
        $0.idle[200] = .idle(since: Scene.ago(hours: 3, minutes: 2), exactly: false)
      }),
    Case(
      "an idle MCP server of a working Session", .inUse, working,
      in: .session(.working, mcpServer(200, after: 0))),
    Case(
      "an idle process of a Session that waits for an answer", .yourCall,
      "Its Session \"Checkout redesign\" is waiting for your answer, \(example3h)",
      in: .session(.waiting, importJob)),
    Case(
      "an idle process of a Session with work in the background", .yourCall,
      "Its Session \"Checkout redesign\" has work in the background, \(example3h)",
      in: .session(.background, importJob)),
    Case(
      "an idle server of a working Session that a browser shows a page of", .inUse, working,
      in: Scene.session(.working, server, Scene.browser).with {
        $0.sockets = .connecting([(70, 200)])
      }),
    Case(
      "an idle server when nobody asked who is connected", .inUse, working,
      in: Scene.session(.working, server).with { $0.sockets = nil }),
    Case(
      "an idle server whose connections cannot be read", .inUse, working,
      in: Scene.session(.working, server).with { $0.sockets = .connecting([], unreadable: [200]) }),
    Case(
      "a server that worked nine minutes ago", .inUse, working,
      in: Scene.session(.working, server).with {
        $0.idle[200] = .idle(since: Scene.ago(minutes: 9), exactly: true)
      }),
    Case(
      "an idle server with a child that works", .inUse, working,
      in: Scene.session(.working, server, .make(201, parent: 200, path: "/opt/bin/esbuild")).with {
        $0.idle[201] = busy(minutes: 1)
      }),
    Case(
      "an idle server nobody has watched", .inUse, working,
      in: Scene.session(.working, server).with { $0.idle[200] = .notWatched }),
    Case(
      "an idle server with a child nobody has watched", .inUse, working,
      in: Scene.session(.working, server, .make(201, parent: 200, path: "/opt/bin/esbuild")).with {
        $0.idle[201] = .notWatched
      }),
    Case(
      "a shell of a working Session in which one of another Harness rests", .inUse, working,
      in: Scene.session(
        .working, .make(200, parent: 100, path: "/bin/sh"),
        .make(201, parent: 200, path: "/opt/bin/codex")
      ).with {
        $0.sessions.append(
          .make("b", root: .make(201, path: "/opt/bin/codex"), harness: .codex))
      }),
    Case(
      "a shell that has started an MCP server", .inUse, working,
      in: .session(
        .working, .make(200, parent: 100, path: "/bin/sh"),
        .make(201, parent: 200, path: "/opt/bin/files-mcp"))),
    Case(
      "what an MCP server has started", .inUse, working, of: 201,
      in: .session(
        .working, .make(200, parent: 100, path: "/opt/bin/files-mcp"),
        .make(201, parent: 200, path: "/opt/bin/worker"))),
    Case(
      "the idle window of a working Session", .inUse, working, of: 100, in: .session(.working)),
    Case(
      "the server of its own that a window of OpenCode has started", .inUse,
      "Its Session \"Checkout redesign\" is waiting for your answer.", of: 101,
      in: ownServer),
    Case(
      "a language server that rests in a working Session", .yourCall,
      "Its Session \"Checkout redesign\" is working, \(example3h)",
      in: .session(.working, .make(200, parent: 100, path: "/opt/bin/gopls"))),
    Case(
      "a language server that works in a working Session", .inUse, working,
      in: Scene.session(.working, .make(200, parent: 100, path: "/opt/bin/gopls")).with {
        $0.idle[200] = busy(minutes: 1)
      }),
    Case(
      "an application that rests in a working Session", .yourCall,
      "Its Session \"Checkout redesign\" is working, \(example3h)",
      in: .session(
        .working,
        .make(200, parent: 100, path: "/Applications/Example.app/Contents/MacOS/Example"))),
    Case(
      "the shell a Session works in", .inUse,
      "The Session \"Checkout redesign\" in it is working.", of: 90, in: .session(.working)),
    Case(
      "the terminal application of a Session that waits", .inUse,
      "The Session \"Checkout redesign\" in it is waiting for your answer.", of: 80,
      in: .session(.waiting)),
    Case(
      "a terminal application in which several Sessions work", .inUse,
      "2 Sessions are working in it.", of: 80, in: twoSessions(.working, .working)),
    Case(
      "a terminal application in which several Sessions wait", .inUse,
      "2 Sessions in it are waiting for your answer.", of: 80, in: twoSessions(.waiting, .waiting)),
    Case(
      "a terminal application of several Sessions with work in the background", .inUse,
      "2 Sessions in it have work in the background.", of: 80,
      in: twoSessions(.background, .background)),
    Case(
      "a terminal application of a Session that waits and one that works", .inUse,
      "The Session \"Rate limiter\" in it is working.", of: 80,
      in: twoSessions(.waiting, .working)),
    Case(
      "a terminal application of a Session with work in the background and one that waits", .inUse,
      "The Session \"Rate limiter\" in it is waiting for your answer.", of: 80,
      in: twoSessions(.background, .waiting)),
    Case(
      "a terminal application with two windows of one Session", .inUse,
      "The Session \"Checkout redesign\" in it is working.", of: 80,
      in: secondWindow(.make(300, parent: 90, path: "/opt/bin/claude"))),
    Case(
      "a terminal application with only the second window of a Session", .inUse,
      "The Session \"Checkout redesign\" in it is working.", of: 81,
      in: secondWindow(
        .make(300, parent: 81, path: "/opt/bin/claude"),
        .make(81, path: "/Applications/Other Terminal.app/Contents/MacOS/Other Terminal"))),
    Case(
      "a terminal server a Session works in, which launchd started once", .inUse,
      "The Session \"Checkout redesign\" in it is working.", of: 50,
      in: Scene.session(.working, .make(50, path: "/opt/homebrew/bin/tmux")).with {
        $0.processes[2] = .make(
          100, parent: 50, path: "/opt/bin/claude", cwd: Scene.storefront, terminal: true)
        $0.launch = Scene.item(pid: 50, restart: .never)
      }),

    Case(
      "a build that works in an idle Session", .inUse, "It is working right now.",
      in: Scene.session(.idle, active: 2, importJob).with { $0.idle[200] = busy(minutes: 5) }),
    Case(
      "a build that has just stopped working in an idle Session", .inUse,
      "It worked a moment ago.",
      in: Scene.session(.idle, active: 2, importJob).with { $0.idle[200] = seen(minutes: 1) }),
    Case(
      "an application that works in an idle Session", .inUse, "It is working right now.",
      in: Scene.session(
        .idle, active: 2,
        .make(200, parent: 100, path: "/Applications/Example.app/Contents/MacOS/Example")
      ).with { $0.idle[200] = busy(minutes: 5) }),
    Case(
      "a process of an idle Session that somebody uses", .inUse,
      "Example Browser is connected to it.",
      in: Scene.session(.idle, active: 2, importJob, Scene.browser).with {
        $0.sockets = .connecting([(70, 200)])
      }),
    Case(
      "a process of an idle Session", .yourCall,
      "Its Session \"Checkout redesign\" has been idle for 2h 0m.",
      in: .session(.idle, active: 2, importJob)),
    Case(
      "an application in an idle Session", .yourCall, "Quit it if you do not need it.",
      in: .session(
        .idle, active: 2,
        .make(200, parent: 100, path: "/Applications/Example.app/Contents/MacOS/Example"))),
    Case(
      "a build server in an idle Session", .yourCall,
      "Its Session \"Checkout redesign\" has been idle for 2h 0m.",
      in: Scene.session(.idle, active: 2).with {
        $0.processes.append(
          .make(
            200, path: gradle.executablePath, arguments: gradle.arguments, markers: ["ID": "a"]))
      }),
    Case(
      "a process of an idle Session of which nobody knows since when", .yourCall,
      "Its Session \"Checkout redesign\" is idle.",
      in: Scene.session(.idle, importJob).with {
        $0.sessions = [
          .make("a", root: Scene.window, project: Scene.storefront, title: "Checkout redesign")
        ]
      }),
    Case(
      "a process of a Session of which nobody knows what it does", .yourCall,
      "Nobody can tell whether its Session \"Checkout redesign\" is working.",
      in: .session(.unknown, importJob)),
    Case(
      "a process of an idle Session that launchd has started once", .yourCall,
      "Its Session \"Checkout redesign\" has been idle for 2h 0m.",
      in: Scene.session(.idle, active: 2, importJob).with {
        $0.processes[2] = .make(100, path: "/opt/bin/claude", cwd: Scene.storefront)
        $0.launch = Scene.item(pid: 100, restart: .never)
      }),
    Case(
      "a process of an idle Session in a terminal server that launchd started once", .yourCall,
      "Its Session \"Checkout redesign\" has been idle for 2h 0m.",
      in: Scene.session(.idle, active: 2, importJob, .make(50, path: "/opt/homebrew/bin/tmux"))
        .with {
          $0.processes[2] = .make(
            100, parent: 50, path: "/opt/bin/claude", cwd: Scene.storefront, terminal: true)
          $0.launch = Scene.item(pid: 50, restart: .never)
        }),
  ]

  /// Two Sessions next to each other in one terminal application, the second one with Codex.
  static func twoSessions(_ first: SessionState, _ second: SessionState) -> Scene {
    let codex = ProcessRecord.make(300, parent: 90, path: "/opt/bin/codex")
    return Scene.session(first, codex).with {
      $0.sessions.append(
        .make(
          "b", root: codex, harness: .codex, title: "Rate limiter", state: second,
          lastActivity: Scene.now))
    }
  }

  /// A working Session with a second window on the same conversation.
  static func secondWindow(_ window: ProcessRecord, _ more: ProcessRecord...) -> Scene {
    Scene.session(.working, window).with {
      $0.processes += more
      $0.sessions = [
        .make(
          "a", root: Scene.window, project: Scene.storefront, title: "Checkout redesign",
          state: .working, lastActivity: Scene.now, otherWindows: [window])
      ]
    }
  }

  /// A window of OpenCode that waits for an answer, with the server that does its work.
  static let ownServer: Scene = {
    let window = ProcessRecord.make(
      100, parent: 90, path: "/opt/bin/opencode", cwd: Scene.storefront, terminal: true)
    return Scene(
      processes: [
        Scene.terminal, Scene.shell, window,
        .make(
          101, parent: 100, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--stdio"]),
      ],
      sessions: [
        .make(
          "a", root: window, harness: .openCode, project: Scene.storefront,
          title: "Checkout redesign", state: .waiting, lastActivity: Scene.now)
      ])
  }()

  // MARK: Everything else

  static let others: [Case] = [
    Case(
      "a database that a program uses", .inUse, "Example Browser is connected to it.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/postgres"), Scene.browser],
        sockets: .connecting([(70, 200)]))),
    Case(
      "a database of which the one that used it has just ended", .inUse,
      "Something on this Mac is connected to it.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/postgres")], sockets: .connecting([(999, 200)]))),
    Case(
      "a language server that somebody uses", .inUse, "Example Browser is connected to it.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/gopls"), Scene.browser],
        sockets: .connecting([(70, 200)]))),
    Case(
      "an application that somebody uses", .inUse, "Example Browser is connected to it.",
      in: Scene(
        processes: [
          .make(200, path: "/Applications/Example.app/Contents/MacOS/Example"), Scene.browser,
        ], sockets: .connecting([(70, 200)]))),
    Case(
      "a background item that is started once and that somebody uses", .inUse,
      "Example Browser is connected to it.",
      in: on(Scene.item(restart: .never), example, Scene.browser).with {
        $0.sockets = .connecting([(70, 200)])
      }),
    Case(
      "a server in a Project that works on what its client asked for", .inUse,
      "Example Browser is connected to it.",
      in: Scene.leftBehind(
        .make(200, path: "/opt/bin/example", cwd: Scene.storefront), Scene.browser
      ).with {
        $0.sockets = .connecting([(70, 200)])
        $0.idle[200] = busy(minutes: 1)
      }),
    Case(
      "a background item in the folder of a Project that works", .inUse,
      "It is working right now.",
      in: Scene.leftBehind(.make(200, path: "/opt/bin/example", cwd: Scene.storefront)).with {
        $0.launch = Scene.item(restart: .never)
        $0.idle[200] = busy(minutes: 1)
      }),
    Case(
      "an application", .yourCall, "Quit it if you do not need it.", of: 70,
      in: Scene(processes: [Scene.browser])),
    Case(
      "an application that works", .yourCall, "Quit it if you do not need it.", of: 70,
      in: Scene(processes: [Scene.browser], idle: [70: busy(hours: 1)])),
    Case(
      "a helper of an application", .yourCall, "It is part of Example Browser.",
      in: Scene(processes: [
        Scene.browser,
        .make(
          200, parent: 70,
          path: "/Applications/Example Browser.app/Contents/Frameworks/Example Browser Helper"),
      ])),
    Case(
      "an application of macOS that a person has opened", .yourCall,
      "Quit it if you do not need it.",
      in: Scene(processes: [
        .make(200, path: "/System/Applications/Calculator.app/Contents/MacOS/Calculator")
      ])),
    Case(
      "a script with an icon in the Dock", .yourCall, "Quit it if you do not need it.",
      in: Scene(processes: [
        .make(
          200, path: "/opt/bin/python3", arguments: ["python3", "/work/tools/viewer.py"],
          inDock: true)
      ])),
    Case(
      "a helper of an application that launchd starts once", .yourCall,
      "It is part of Example.",
      in: on(
        Scene.item(restart: .never),
        .make(200, path: "/Applications/Example.app/Contents/Helpers/example-agent"))),
    Case(
      "the virtual machine of an application, which macOS runs for it", .yourCall,
      "It is part of Docker Desktop.",
      in: BelongingTests.machine(of: "Docker Desktop")),
    Case(
      "a background item that is started again only after a crash", .yourCall,
      mayBeScheduled + "com.example.sync.", in: on(Scene.item(restart: .afterCrash), example)),
    Case(
      "a background item that is started again under a condition", .yourCall,
      mayBeScheduled + "com.example.sync.", in: on(Scene.item(restart: .onCondition), example)),
    Case(
      "a background item of which no file tells anything", .yourCall,
      mayBeScheduled + "com.example.sync.",
      in: on(
        LaunchState(readAt: Scene.now, person: .init(labelByPID: [200: "com.example.sync"])),
        example)),
    Case(
      "what a background item that always runs has started", .yourCall,
      mayBeScheduled + "com.example.sync.", of: 201,
      in: on(Scene.item(), example, .make(201, parent: 200, path: "/opt/bin/worker"))),
    Case(
      "a background item in the folder of a Project that rests", .yourCall,
      mayBeScheduled + "com.example.sync.",
      in: Scene.leftBehind(.make(200, path: "/opt/bin/example", cwd: Scene.storefront)).with {
        $0.launch = Scene.item(restart: .never)
      }),
    Case(
      "a shell somebody has opened in a terminal server that launchd starts on a schedule",
      .yourCall, mayBeScheduled + "com.example.sync.", in: terminalOnSchedule),
    Case(
      "what that shell has started, away from its terminal", .yourCall,
      mayBeScheduled + "com.example.sync.", of: 201, in: terminalOnSchedule),
    Case(
      "an unknown program that has worked for hours", .yourCall,
      "Working without a break for 5h 12m, and nothing says what it is for.",
      in: Scene(processes: [example], idle: [200: busy(hours: 5, minutes: 12)])),
    Case(
      "a known program that has worked for hours", .yourCall,
      "Working without a break for 5h 12m.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/ffmpeg")],
        idle: [200: busy(hours: 5, minutes: 12)])),
    Case(
      "a program with a child that has worked for longer than itself", .yourCall,
      "Working without a break for 5h 0m, and nothing says what it is for.",
      in: Scene(
        processes: [example, .make(201, parent: 200, path: "/opt/bin/worker")],
        idle: [200: busy(hours: 1), 201: busy(hours: 5)])),
    Case(
      "a known program of which nobody saw since when it works", .yourCall, "Working right now.",
      in: Scene(processes: [.make(200, path: "/opt/bin/ffmpeg")], idle: [200: .busy(since: nil)])),
    Case(
      "a known program that rests", .yourCall, "Idle for 3h 2m.",
      in: Scene(processes: [.make(200, path: "/opt/bin/ffmpeg")])),
    Case(
      "a known program that rested before anybody watched", .yourCall,
      "Idle for at least 3h 2m.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/ffmpeg")],
        idle: [200: .idle(since: Scene.ago(hours: 3, minutes: 2), exactly: false)])),
    Case(
      "a known program with a child that nobody has watched for as long", .yourCall,
      "Idle for at least 1h 0m.",
      in: withChild(.idle(since: Scene.ago(hours: 1), exactly: false))),
    Case(
      "a known program that worked after somebody began to watch its child", .yourCall,
      "Idle for 3h 2m.", in: withChild(.idle(since: Scene.ago(hours: 4), exactly: false))),
    Case(
      "a known program with a child nobody watches", .yourCall,
      "Nobody has watched whether it works.", in: withChild(.notWatched)),
    Case(
      "a known program nobody watches", .yourCall, "Nobody has watched whether it works.",
      in: Scene(processes: [.make(200, path: "/opt/bin/ffmpeg")], idle: [200: .notWatched])),
    Case(
      "supervisord that uv has started", .yourCall, "Idle for 3h 2m.", of: 61,
      in: Scene(processes: [
        .make(60, path: "/opt/bin/uv", arguments: ["uv", "run", "supervisord"]),
        .make(
          61, parent: 60, path: supervisord.executablePath, arguments: supervisord.arguments),
      ])),
    Case(
      "PM2 itself, which nobody starts again", .yourCall, "Idle for 3h 2m.", of: 60,
      in: managed(in: pm2)),
    Case(
      "what a server that PM2 runs has started", .yourCall, "Idle for 3h 2m.", of: 201,
      in: managed(in: pm2, .make(201, parent: 200, path: "/opt/bin/ffmpeg"))),
    Case(
      "a program that has only called somebody else", .yourCall, "Idle for 3h 2m.",
      in: Scene(
        processes: [.make(200, path: "/opt/bin/ffmpeg")], sockets: .callingOut(200))),
    Case(
      "a shell script that nobody waits for any more", .yourCall, "Idle for 3h 2m.",
      in: Scene(processes: [
        .make(200, path: "/bin/bash", arguments: ["bash", "/work/tools/backup.sh"])
      ])),
    Case(
      "a shell in a terminal application", .yourCall, "Idle for 3h 2m.", of: 90,
      in: Scene(processes: [Scene.terminal, Scene.shell])),
  ]

  /// A shell that somebody has opened in a terminal server which launchd starts every ten minutes.
  static let terminalOnSchedule = on(
    Scene.item(pid: 50, restart: .never, every: 600),
    .make(50, path: "/opt/homebrew/bin/tmux"),
    .make(200, parent: 50, path: "/bin/zsh", terminal: true),
    .make(201, parent: 200, path: "/opt/bin/worker"))

  /// A program that rests, and something it has started.
  static func withChild(_ idle: IdleTime) -> Scene {
    Scene(
      processes: [
        .make(200, path: "/opt/bin/ffmpeg"), .make(201, parent: 200, path: "/opt/bin/worker"),
      ], idle: [201: idle])
  }

  static let webContent = ProcessRecord.make(
    200,
    path: "/System/Library/Frameworks/WebKit.framework/XPCServices/"
      + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent")
}
