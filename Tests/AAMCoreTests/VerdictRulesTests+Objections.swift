import AAMCore
import Foundation

/// The cases for what is Stale and cannot go, because something speaks against it.
extension VerdictRulesTests {
  static let objections: [Case] = [
    Case(
      "a server a browser shows a page of", .yourCall,
      "No work for 3h 2m, but Example Browser is connected to it.",
      in: Scene.leftBehind(leftServer, Scene.browser).with {
        $0.sockets = .connecting([(70, 200)])
      }),
    Case(
      "a leftover that still computes", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.", in: leftOneStillWorking),
    Case(
      "a language server that was left behind and still works", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: Scene.leftBehind(.make(200, path: node, arguments: tsserver, markers: ofGone)).with {
        $0.idle[200] = .busy(since: nil)
      }),
    Case(
      "a program of macOS that a Session has left behind and that still works", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: leftService.with { $0.idle[200] = busy(hours: 5) }),
    Case(
      "a quiet leftover with a child that still computes", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker")).with {
        $0.idle[201] = .busy(since: Scene.ago(hours: 5))
      }),
    Case(
      "a leftover that worked a minute ago", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: Scene.leftBehind(left).with { $0.idle[200] = seen(minutes: 1) }),
    Case(
      "a leftover that worked two minutes ago and not a second longer", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: Scene.leftBehind(left).with { $0.idle[200] = seen(minutes: 2) }),
    Case(
      "a leftover that worked just over two minutes ago", .yourCall,
      "Its Session ended 5h 2m ago, but it worked 2 min ago.",
      in: Scene.leftBehind(left).with { $0.idle[200] = seen(minutes: 2.01) }),
    Case(
      "a leftover that worked five minutes ago", .yourCall,
      "Its Session ended 5h 2m ago, but it worked 5 min ago.",
      in: Scene.leftBehind(left).with { $0.idle[200] = seen(minutes: 5) }),
    Case(
      "a quiet leftover with a child that worked five minutes ago", .yourCall,
      "Its Session ended 5h 2m ago, but it worked 5 min ago.",
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker")).with {
        $0.idle[201] = seen(minutes: 5)
      }),
    Case(
      "a leftover that worked just under ten minutes ago", .yourCall,
      "Its Session ended 5h 2m ago, but it worked 9 min ago.",
      in: Scene.leftBehind(left).with { $0.idle[200] = seen(minutes: 9.99) }),
    Case(
      "a Session that waits for an answer since yesterday", .yourCall,
      "It has been waiting for your answer for 1d 2h.", of: 100,
      in: .session(.waiting, active: 26)),
    Case(
      "a Session whose work goes on in the background", .yourCall,
      "No activity for 1d 2h, but work it started is still running in the background.", of: 100,
      in: .session(.background, active: 26)),
    Case(
      "an application in a Session that waits for an answer", .yourCall,
      "It has been waiting for your answer for 1d 2h.",
      in: .session(
        .waiting, active: 26,
        .make(200, parent: 100, path: "/Applications/Example.app/Contents/MacOS/Example"))),
    Case(
      "a Session nobody touched for a day with another open one in it", .yourCall,
      "The open Session \"Rate limiter\" runs in it.", of: 100,
      in: Scene.session(.idle, active: 30, .make(200, parent: 100, path: "/opt/bin/claude")).with {
        $0.sessions.append(openSession(200))
      }),
    Case(
      "one with two windows of another open Session in it", .yourCall,
      "The open Session \"Rate limiter\" runs in it.", of: 100,
      in: withTwoWindows.with {
        $0.sessions.append(
          .make(
            "b", root: .make(200, path: "/opt/bin/claude"), title: "Rate limiter",
            lastActivity: Scene.ago(hours: 1), otherWindows: [.make(210, path: "/opt/bin/claude")]))
      }),
    Case(
      "one with two other open Sessions in it", .yourCall, "2 open Sessions run in it.", of: 100,
      in: withTwoWindows.with {
        $0.sessions += [openSession(200), openSession(210)]
      }),
    Case(
      "an idle server with a second window of its own Session in it", .yourCall,
      "The open Session \"Checkout redesign\" runs in it.",
      in: Scene.session(
        .idle, active: 3, server, .make(210, parent: 200, path: "/opt/bin/claude")
      ).with {
        $0.sessions[0] = .make(
          "a", root: Scene.window, project: Scene.storefront, title: "Checkout redesign",
          lastActivity: Scene.ago(hours: 3), otherWindows: [.make(210, path: "/opt/bin/claude")])
      }),
    Case(
      "a window that may show another conversation by now", .yourCall,
      "No activity for 1d 6h, but it may show \"Fix the login\" by now.", of: 100,
      in: mayShow("Fix the login", active: 30)),
    Case(
      "a window that may show another conversation without a title", .yourCall,
      "No activity for 1d 6h, but it may show another conversation by now.", of: 100,
      in: mayShow(nil, active: 30)),
    Case(
      "an older copy of an MCP server in a working Session", .yourCall,
      "A newer copy of it runs in the same Session, but nobody can tell which one the Session "
        + "uses.",
      in: .session(.working, mcpServer(200, after: 100), mcpServer(210, after: 9000))),
    Case(
      "a leftover that such an older copy is connected to", .yourCall,
      "Its Session ended 5h 2m ago, but dev.mjs is connected to it.", of: 300,
      in: Scene.session(
        .waiting, active: 5, mcpServer(200, after: 100), mcpServer(210, after: 9000),
        .make(201, parent: 200, path: node, arguments: dev, cwd: Scene.storefront),
        .make(300, path: "/opt/bin/redis-server", markers: ofGone)
      ).with {
        $0.memory = Scene.leftBehind().memory
        $0.sockets = .connecting([(201, 300)])
      }),
    Case(
      "an idle server that such an older copy has started", .yourCall,
      "A newer copy of it runs in the same Session, but nobody can tell which one the Session "
        + "uses.", of: 201,
      in: .session(
        .waiting, active: 5, mcpServer(200, after: 100), mcpServer(210, after: 9000),
        .make(201, parent: 200, path: node, arguments: dev, cwd: Scene.storefront))),
    Case(
      "a command that was left behind with its container", .yourCall,
      "Its Session ended 5h 2m ago, but it runs a container, and nobody can tell whether "
        + "something uses that.",
      in: .leftBehind(
        .make(
          200, path: "/opt/bin/docker", arguments: ["docker", "run", "example"], markers: ofGone))),
    Case(
      "a virtual machine that was left behind", .yourCall,
      "Its Session ended 5h 2m ago, but it is a virtual machine, and nobody can tell whether "
        + "something uses what runs in it.",
      in: .leftBehind(.make(200, path: "/opt/bin/vfkit", markers: ofGone))),
    Case(
      "what keeps a virtual machine running and was left behind", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps a virtual machine running, and nobody can tell "
        + "whether something uses what runs in it.",
      in: .leftBehind(
        .make(
          200, path: "/opt/bin/limactl", arguments: ["limactl", "hostagent"], markers: ofGone))),
    Case(
      "a script that was left behind with a virtual machine in it", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps a virtual machine running, and nobody can tell "
        + "whether something uses what runs in it.",
      in: .leftBehind(left, .make(201, parent: 200, path: "/opt/bin/vfkit"))),
    Case(
      "a virtual machine of Tart that was left behind", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps a virtual machine running, and nobody can tell "
        + "whether something uses what runs in it.",
      in: .leftBehind(
        .make(200, path: "/opt/bin/tart", arguments: ["tart", "run", "example"], markers: ofGone))),
    Case(
      "a sandbox that was left behind and that macOS lets run virtual machines", .yourCall,
      "Its Session ended 5h 2m ago, but a virtual machine may run in it, and nobody can tell "
        + "whether something uses that.",
      in: sandbox),
    Case(
      "a script that was left behind with such a sandbox in it", .yourCall,
      "Its Session ended 5h 2m ago, but a virtual machine may run in it, and nobody can tell "
        + "whether something uses that.",
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/sandbox")).with {
        $0.mayRunMachines = [201]
      }),
    Case(
      "a script that was left behind with an application in it that keeps one running", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps a virtual machine running, and nobody can tell "
        + "whether something uses what runs in it.",
      in: .leftBehind(
        left, application(201), .make(202, parent: 201, path: "/opt/bin/limactl"))),
    Case(
      "a script that was left behind with an application in it that may run one", .yourCall,
      "Its Session ended 5h 2m ago, but a virtual machine may run in it, and nobody can tell "
        + "whether something uses that.",
      in: Scene.leftBehind(left, application(201)).with { $0.mayRunMachines = [201] }),
    Case(
      "a script that was left behind with an application whose helper may run one", .yourCall,
      "Its Session ended 5h 2m ago, but a virtual machine may run in it, and nobody can tell "
        + "whether something uses that.",
      in: Scene.leftBehind(
        left, application(201), .make(202, parent: 201, path: "/opt/bin/worker")
      ).with { $0.mayRunMachines = [202] }),
    Case(
      "a leftover that keeps the Mac awake", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps this Mac awake.",
      in: Scene.leftBehind(.make(200, path: "/usr/bin/caffeinate", markers: ofGone)).with {
        $0.keepAwake = [200]
      }),
    Case(
      "a leftover the app was started from", .yourCall,
      "Its Session ended 5h 2m ago, but Agent Activity Monitor runs in it.", of: 202,
      in: withApp),
    Case(
      "a leftover with something in it that must not be ended", .yourCall,
      "Its Session ended 5h 2m ago, but loginwindow runs in it and has to stay.",
      in: .leftBehind(left, .make(201, parent: 200, path: loginwindow, markers: ofGone))),
    Case(
      "a script that was left behind and waits for what it runs as root", .yourCall,
      "Its Session ended 5h 2m ago, but restic runs in it as root, and nobody can tell whether "
        + "that still works.",
      in: .leftBehind(left, sudo(201, in: 200), .make(202, parent: 201, path: restic, user: 0))),
    Case(
      "a script that was left behind and runs something for the person through root", .yourCall,
      "Its Session ended 5h 2m ago, but sudo runs in it as root, and nobody can tell whether "
        + "that still works.",
      in: .leftBehind(left, sudo(201, in: 200), .make(202, parent: 201, path: "/opt/bin/worker"))),
    Case(
      "a script that was left behind with a program of another person in it", .yourCall,
      "Its Session ended 5h 2m ago, but worker runs in it as another user, and nobody can tell "
        + "whether that still works.",
      in: .leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker", user: 502))),
    Case(
      "a Session nobody touched for a day with something in it that runs as root", .yourCall,
      "No activity for 1d 6h, but sudo runs in it as root, and nobody can tell whether that still "
        + "works.", of: 100, in: .session(.idle, active: 30, sudo)),
    Case(
      "a leftover nobody has watched", .yourCall,
      "Its Session ended 5h 2m ago, but nobody has watched whether it still works.",
      in: Scene.leftBehind(left).with { $0.idle[200] = .notWatched }),
    Case(
      "a leftover the app has only just begun to watch", .yourCall,
      "Its Session ended 5h 2m ago, but the app has seen it idle for only 3 min.",
      in: Scene.leftBehind(left).with {
        $0.idle[200] = .idle(since: Scene.ago(minutes: 3), exactly: false)
      }),
    Case(
      "a leftover the app has watched for a few seconds", .yourCall,
      "Its Session ended 5h 2m ago, but the app has seen it idle for less than a minute.",
      in: Scene.leftBehind(left).with {
        $0.idle[200] = .idle(since: Scene.ago(minutes: 0.5), exactly: false)
      }),
    Case(
      "a leftover with a child the app has only just begun to watch", .yourCall,
      "Its Session ended 5h 2m ago, but the app has seen it idle for only 3 min.",
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker")).with {
        $0.idle[200] = .idle(since: Scene.ago(hours: 3), exactly: false)
        $0.idle[201] = .idle(since: Scene.ago(minutes: 3), exactly: false)
      }),
    Case(
      "a leftover when nobody asked who is connected", .yourCall,
      "Its Session ended 5h 2m ago, but macOS does not say who is connected to it.",
      in: Scene.leftBehind(left).with { $0.sockets = nil }),
    Case(
      "a leftover whose connections cannot be read", .yourCall,
      "Its Session ended 5h 2m ago, but macOS does not say who is connected to it.",
      in: Scene.leftBehind(left).with { $0.sockets = .connecting([], unreadable: [200]) }),
    Case(
      "a leftover when macOS does not say who keeps it awake", .yourCall,
      "Its Session ended 5h 2m ago, but macOS does not say whether it keeps this Mac awake.",
      in: Scene.leftBehind(left).with { $0.keepAwake = nil }),
    Case(
      "a leftover when macOS does not say who may run virtual machines", .yourCall,
      "Its Session ended 5h 2m ago, but macOS does not say whether a virtual machine may run in "
        + "it.",
      in: Scene.leftBehind(left).with { $0.mayRunMachines = nil }),
    Case(
      "a forgotten simulator that worked five minutes ago", .yourCall,
      "Nothing worked in the Project for 5h 2m, but it worked 5 min ago.",
      in: Scene.leftBehind(simulator).with {
        $0.launch = inSimulator
        $0.idle[200] = seen(minutes: 5)
      }),
    Case(
      "a build server that somebody is connected to", .yourCall,
      "No work for 3h 2m, but Example Browser is connected to it.",
      in: Scene(processes: [gradle, Scene.browser], sockets: .connecting([(70, 200)]))),
    Case(
      "a leftover with an application in it", .yourCall,
      "Its Session ended 5h 2m ago, but Example runs in it and would end too.",
      in: .leftBehind(
        left, .make(201, parent: 200, path: "/Applications/Example.app/Contents/MacOS/Example"))),
    Case(
      "a leftover with something in it that belongs to a live Session", .yourCall,
      "Its Session ended 5h 2m ago, but worker runs in it and would end too.",
      in: Scene.session(
        .working, left, .make(201, parent: 200, path: "/opt/bin/worker", markers: ["ID": "a"])
      ).with { $0.memory = Scene.leftBehind().memory }),
  ]

  /// Of each objection and the one after it, when both hold. What a person should know most is told.
  static let severalObjections: [Case] = [
    Case(
      "it works, and somebody is connected to it", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: leftOneStillWorking.with {
        $0.processes.append(Scene.browser)
        $0.sockets = .connecting([(70, 200)])
      }),
    Case(
      "somebody is connected to it, and it waits for an answer", .yourCall,
      "No activity for 1d 2h, but Example Browser is connected to it.",
      in: Scene.session(.waiting, active: 26, server, Scene.browser).with {
        $0.sockets = .connecting([(70, 200)])
      }),
    Case(
      "it waits for an answer, and another open Session runs in it", .yourCall,
      "It has been waiting for your answer for 1d 2h.", of: 100,
      in: Scene.session(.waiting, active: 26, .make(200, parent: 100, path: "/opt/bin/claude"))
        .with { $0.sessions.append(openSession(200)) }),
    Case(
      "another open Session runs in it, and it may show another conversation", .yourCall,
      "The open Session \"Rate limiter\" runs in it.", of: 100,
      in: mayShow("Fix the login", active: 30, .make(200, parent: 100, path: "/opt/bin/claude"))
        .with { $0.sessions.append(openSession(200)) }),
    Case(
      "it is an older copy, and it runs a container", .yourCall,
      "A newer copy of it runs in the same Session, but nobody can tell which one the Session "
        + "uses.",
      in: .session(
        .working, mcpServer(200, after: 100), mcpServer(210, after: 9000),
        .make(201, parent: 200, path: "/opt/bin/docker", arguments: ["docker", "run", "example"]))),
    Case(
      "it runs a container and a virtual machine", .yourCall,
      "Its Session ended 5h 2m ago, but it runs a container, and nobody can tell whether "
        + "something uses that.",
      in: .leftBehind(
        left, .make(201, parent: 200, path: "/opt/bin/docker"),
        .make(202, parent: 200, path: "/opt/bin/vfkit"))),
    Case(
      "it is a virtual machine, and keeps the Mac awake", .yourCall,
      "Its Session ended 5h 2m ago, but it is a virtual machine, and nobody can tell whether "
        + "something uses what runs in it.",
      in: Scene.leftBehind(.make(200, path: "/opt/bin/vfkit", markers: ofGone)).with {
        $0.keepAwake = [200]
      }),
    Case(
      "a virtual machine runs in it, and another one may", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps a virtual machine running, and nobody can tell "
        + "whether something uses what runs in it.",
      in: sandbox.with {
        $0.processes.append(.make(201, parent: 200, path: "/opt/bin/vfkit"))
      }),
    Case(
      "a virtual machine may run in it, and it keeps the Mac awake", .yourCall,
      "Its Session ended 5h 2m ago, but a virtual machine may run in it, and nobody can tell "
        + "whether something uses that.",
      in: sandbox.with { $0.keepAwake = [200] }),
    Case(
      "a virtual machine may run in it, and it holds terminals", .yourCall,
      "Its Session ended 5h 2m ago, but a virtual machine may run in it, and nobody can tell "
        + "whether something uses that.",
      in: sandbox.with { $0.processes.append(.make(201, parent: 200, path: "/opt/bin/tmux")) }),
    Case(
      "it holds terminals, and it keeps the Mac awake", .yourCall, terminals, of: 50,
      in: withTerminals.with { $0.keepAwake = [51] }),
    Case(
      "it holds terminals, and supervisord runs in one of them", .yourCall, terminals, of: 50,
      in: withTerminals.with {
        $0.processes += [
          .make(
            60, parent: 51, path: supervisord.executablePath, arguments: supervisord.arguments),
          runs(200, for: 60),
        ]
      }),
    Case(
      "it is still working, and it has started an engine", .yourCall,
      "Its Session ended 5h 2m ago, but it is still working.",
      in: Scene.leftBehind(left).serving(below: 200).with { $0.idle[200] = busy(hours: 1) }),
    Case(
      "supervisord reads what the engine writes that it runs", .yourCall, withTwo, of: 60,
      in: Scene.leftBehind(leftSupervisord).serving(below: 60).with {
        $0.sockets = .piping([(from: 300, to: 60)])
      }),
    Case(
      "supervisord runs an engine and something else", .yourCall, withTwo, of: 60,
      in: withPrograms.serving(below: 60)),
    Case(
      "supervisord runs something in it, and it keeps the Mac awake", .yourCall, supervised, of: 60,
      in: withPrograms.with { $0.keepAwake = [200] }),
    Case(
      "it keeps the Mac awake, and the app was started from it", .yourCall,
      "Its Session ended 5h 2m ago, but it keeps this Mac awake.", of: 202,
      in: withApp.with { $0.keepAwake = [202] }),
    Case(
      "the app was started from it, and something else would end too", .yourCall,
      "Its Session ended 5h 2m ago, but Agent Activity Monitor runs in it.", of: 202,
      in: withApp.with {
        $0.processes.append(
          .make(203, parent: 202, path: "/Applications/Example.app/Contents/MacOS/Example"))
      }),
    Case(
      "something else would end too, and something runs in it as root", .yourCall,
      "Its Session ended 5h 2m ago, but Example runs in it and would end too.",
      in: .leftBehind(
        left, .make(201, parent: 200, path: "/Applications/Example.app/Contents/MacOS/Example"),
        sudo(202, in: 200))),
    Case(
      "something runs in it as root, and launchd starts it again", .yourCall,
      "No activity for 1d 6h, but sudo runs in it as root, and nobody can tell whether that still "
        + "works.", of: 100, in: unattended(Scene.item(pid: 100), sudo)),
    Case(
      "launchd starts it again, and nobody has watched it", .yourCall,
      "No activity for 1d 6h, but a background item starts it again: com.example.sync.", of: 100,
      in: unattended(Scene.item(pid: 100)).with { $0.idle[100] = .notWatched }),
    Case(
      "PM2 starts it again, and nobody has watched it", .yourCall,
      "Its Session ended 5h 2m ago, but PM2 starts it again.",
      in: Scene.leftBehind(
        pm2, .make(200, parent: 60, path: node, arguments: left.arguments, markers: ofGone)
      ).with { $0.idle[200] = .notWatched }),
    Case(
      "something runs in it as root, and nobody has watched the rest", .yourCall,
      "Its Session ended 5h 2m ago, but sudo runs in it as root, and nobody can tell whether "
        + "that still works.",
      in: Scene.leftBehind(left, sudo(201, in: 200)).with { $0.idle[200] = .notWatched }),
    Case(
      "nobody has watched one part of it, and another part not for long", .yourCall,
      "Its Session ended 5h 2m ago, but nobody has watched whether it still works.",
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker")).with {
        $0.idle[200] = .notWatched
        $0.idle[201] = .idle(since: Scene.ago(minutes: 3), exactly: false)
      }),
    Case(
      "the app has not watched it for long, and macOS does not say who is connected", .yourCall,
      "Its Session ended 5h 2m ago, but the app has seen it idle for only 3 min.",
      in: Scene.leftBehind(left).with {
        $0.idle[200] = .idle(since: Scene.ago(minutes: 3), exactly: false)
        $0.sockets = nil
      }),
    Case(
      "macOS says neither who is connected nor who keeps it awake", .yourCall,
      "Its Session ended 5h 2m ago, but macOS does not say who is connected to it.",
      in: Scene.leftBehind(left).with {
        $0.sockets = nil
        $0.keepAwake = nil
      }),
    Case(
      "macOS does not say who keeps it awake, nor who may run virtual machines", .yourCall,
      "Its Session ended 5h 2m ago, but macOS does not say whether it keeps this Mac awake.",
      in: Scene.leftBehind(left).with {
        $0.keepAwake = nil
        $0.mayRunMachines = nil
      }),
  ]

  /// A Session somebody used an hour ago, in the window with this identifier.
  static func openSession(_ window: Int32) -> Session {
    .make(
      "\(window)", root: .make(window, path: "/opt/bin/claude"), title: "Rate limiter",
      lastActivity: Scene.ago(hours: 1))
  }

  private static let restic = "/opt/bin/restic"

  private static func sudo(_ pid: Int32, in parent: Int32) -> ProcessRecord {
    .make(pid, parent: parent, path: "/usr/bin/sudo", user: 0)
  }

  /// One that the script which was left behind has started.
  private static func application(_ pid: Int32) -> ProcessRecord {
    .make(pid, parent: 200, path: "/Applications/Example.app/Contents/MacOS/Example")
  }

  /// A program that was left behind and that macOS lets run virtual machines.
  static let sandbox = Scene.leftBehind(
    .make(200, path: "/opt/bin/sandbox", markers: ofGone)
  ).with { $0.mayRunMachines = [200] }

  /// A script that was left behind, and from which somebody has started the app and a worker.
  static let withApp = Scene.leftBehind(
    left, .make(201, parent: 200, path: app), .make(202, parent: 200, path: "/opt/bin/worker")
  ).with { $0.protected = [201, 200] }
}
