import AAMCore
import Foundation

/// The cases for what is Stale and would not stay away for long, because somebody starts it again.
extension VerdictRulesTests {
  /// A Session nobody touched for a day, which launchd has started without a terminal.
  ///
  /// - Parameter script: Whether launchd runs a script, and that the window.
  static func unattended(
    _ launch: LaunchState, by script: Bool = false, _ more: ProcessRecord...
  ) -> Scene {
    Scene.session(.idle, active: 30).with {
      $0.processes =
        (script ? [.make(50, path: "/bin/sh")] : [])
        + [.make(100, parent: script ? 50 : 1, path: "/opt/bin/claude", cwd: Scene.storefront)]
        + more
      $0.launch = launch
    }
  }

  static let returning: [Case] = [
    Case(
      "a Session that launchd always runs", .yourCall,
      "No activity for 1d 6h, but a background item starts it again: com.example.sync.", of: 100,
      in: unattended(Scene.item(pid: 100))),
    Case(
      "what such a Session has started", .yourCall,
      "No activity for 1d 6h, but a background item starts it again: com.example.sync.",
      in: unattended(Scene.item(pid: 100), importJob)),
    Case(
      "a Session that launchd runs on a schedule", .yourCall,
      "No activity for 1d 6h, but a background item starts it again every 10 min: "
        + "com.example.sync.", of: 100,
      in: unattended(Scene.item(pid: 50, restart: .never, every: 600), by: true)),
    Case(
      "one that starts at certain times", .yourCall,
      "No activity for 1d 6h, but a background item starts it again on a schedule: "
        + "com.example.sync.", of: 100,
      in: unattended(Scene.item(pid: 100, restart: .never, hasSchedule: true))),
    Case(
      "a Session that launchd starts again after a crash", .yourCall,
      "No activity for 1d 6h, but it belongs to a background item, which may start it again: "
        + "com.example.sync.", of: 100,
      in: unattended(Scene.item(pid: 100, restart: .afterCrash))),
    Case(
      "a Session that launchd starts at the next login", .yourCall,
      "No activity for 1d 6h, but it belongs to a background item, which may start it again: "
        + "com.example.sync.", of: 100,
      in: unattended(Scene.item(pid: 100, restart: .never))),
    Case(
      "a Session of an item that no file tells anything about", .yourCall,
      "No activity for 1d 6h, but it belongs to a background item, which may start it again: "
        + "com.example.sync.", of: 100,
      in: unattended(
        LaunchState(readAt: Scene.now, person: .init(labelByPID: [100: "com.example.sync"])))),
    Case(
      "a Session in a script that launchd always runs, and that goes on", .yourCall,
      "No activity for 1d 6h, but it belongs to a background item, which may start it again: "
        + "com.example.sync.", of: 100,
      in: unattended(Scene.item(pid: 50), by: true)),
    Case(
      "a Session in a terminal that has something detached which launchd always runs", .yourCall,
      "No activity for 1d 6h, but a background item starts it again: com.example.sync.", of: 100,
      in: Scene.session(
        .idle, active: 30, .make(200, path: "/opt/bin/worker", markers: ["ID": "a"])
      ).with { $0.launch = Scene.item() }),
    Case(
      "one that has two such things, of which only the second is always run", .yourCall,
      "No activity for 1d 6h, but a background item starts it again: com.example.sync.", of: 100,
      in: Scene.session(
        .idle, active: 30, .make(200, path: "/opt/bin/worker", markers: ["ID": "a"]),
        .make(210, path: "/opt/bin/worker", markers: ["ID": "a"])
      ).with {
        $0.launch = LaunchState(
          readAt: Scene.now,
          person: .init(
            labelByPID: [200: "com.example.backup", 210: "com.example.sync"],
            items: Scene.item(pid: 210).person.items))
      }),
    Case(
      "an idle server that PM2 runs", .yourCall, "No CPU use for 3h 2m, but PM2 starts it again.",
      in: .leftBehind(pm2, managed(by: 60))),
    Case(
      "one that PM2 runs in a shell", .yourCall, "No CPU use for 3h 2m, but PM2 starts it again.",
      in: .leftBehind(pm2, runsVite(61, for: 60), managed(by: 61))),
    Case(
      "one that PM2 runs through a package manager", .yourCall,
      "No CPU use for 3h 2m, but PM2 starts it again.",
      in: .leftBehind(
        pm2, .make(61, parent: 60, path: node, arguments: ["npm start"]), runsVite(62, for: 61),
        managed(by: 62))),
    Case(
      "one that supervisord runs", .yourCall,
      "No CPU use for 3h 2m, but supervisord starts it again.",
      in: .leftBehind(
        .make(60, path: "/opt/bin/python3", arguments: ["python3", "/opt/bin/supervisord"]),
        managed(by: 60))),
    Case(
      "one that forever runs", .yourCall, "No CPU use for 3h 2m, but forever starts it again.",
      in: .leftBehind(
        .make(60, path: node, arguments: ["node", "/opt/bin/forever", "server.js"]),
        managed(by: 60))),
    Case(
      "a leftover of two processes of which PM2 runs one", .yourCall,
      "Its Session ended 5h 2m ago, but PM2 starts it again.",
      in: .leftBehind(
        pm2, left,
        .make(201, parent: 60, path: node, arguments: left.arguments, markers: ofGone))),
    Case(
      "an idle server that PM2 runs, which has ended with the Session as well", .yourCall,
      "No CPU use for 3h 2m, but PM2 starts it again.",
      in: .leftBehind(leftPM2, managed(by: 60))),
  ]

  /// What nobody starts again, although a program that does so with others is near.
  static let staying: [Case] = [
    Case(
      "PM2 itself, which was left behind with what it runs", .canGo, "Its Session ended 5h 2m ago.",
      of: 60, in: .leftBehind(leftPM2, managed(by: 60))),
    Case(
      "PM2 when something is connected to it that it starts again in part", .canGo,
      "Its Session ended 5h 2m ago.",
      of: 60, in: partlyManaged.with { $0.sockets = .connecting([(300, 60)]) }),
    Case(
      "a server that was started by something PM2 runs", .canGo, "No CPU use for 3h 2m.",
      in: .leftBehind(
        pm2, .make(61, parent: 60, path: node, arguments: ["node /opt/tools/gallery.js"]),
        managed(by: 61))),
    Case(
      "a server that PM2 ran until that ended", .canGo, "No CPU use for 3h 2m.",
      in: .leftBehind(
        .make(60, path: node, arguments: pm2.arguments, zombie: true), managed(by: 60))),
    Case(
      "a server below a command that only shows what PM2 says", .canGo, "No CPU use for 3h 2m.",
      in: .leftBehind(
        .make(60, path: node, arguments: ["node", "/opt/bin/pm2", "logs"]), managed(by: 60))),
  ]

  /// The daemon of PM2, which somebody has started long ago.
  static let pm2 = ProcessRecord.make(
    60, path: node, arguments: ["PM2 v5.4.2: God Daemon (/Users/me/.pm2)"])
  /// The same one, started by the Session that has ended.
  static let leftPM2 = ProcessRecord.make(
    60, path: node, arguments: pm2.arguments, markers: ofGone)

  /// A dev server that somebody else has started for the Session that has ended. PM2 gives what it
  /// runs a name like this one.
  static func managed(by parent: Int32) -> ProcessRecord {
    .make(
      200, parent: parent, path: node,
      arguments: ["node /work/storefront/node_modules/.bin/vite"], cwd: Scene.storefront,
      markers: ofGone)
  }

  /// Two workers of another Session that has ended are one finding, and PM2 runs only the first of
  /// them.
  static let partlyManaged: Scene = {
    func worker(_ pid: Int32, parent: Int32 = 1) -> ProcessRecord {
      .make(
        pid, parent: parent, path: "/opt/bin/worker", cwd: Scene.storefront,
        markers: ["ID": "other"])
    }
    return Scene.leftBehind(leftPM2, worker(200, parent: 60), worker(300)).with {
      $0.remember("other", endedAt: Scene.ago(hours: 7))
    }
  }()

  private static func runsVite(_ pid: Int32, for parent: Int32) -> ProcessRecord {
    .make(pid, parent: parent, path: "/bin/sh", arguments: ["sh", "-c", "vite"])
  }
}
