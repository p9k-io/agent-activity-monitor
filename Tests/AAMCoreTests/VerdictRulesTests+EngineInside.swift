import AAMCore
import Foundation

/// The cases for whoever has started an engine. It works for others and hangs below nothing, but it
/// may end all the same: PM2 and supervisord stop whatever they run, npm hands the request to exit
/// on, and nobody reads any more what the server of forever writes.
extension VerdictRulesTests {
  static let withEngine =
    "Its Session ended 5h 2m ago, but the OpenCode server runs in it and may end too"
  static let withTwo = withEngine + ", and 2 Sessions run in that."

  /// npm with a script of a package, left behind by the Session that has ended.
  static let leftNPM = ProcessRecord.make(
    200, path: node, arguments: ["npm start"], cwd: Scene.storefront, markers: ofGone)

  /// A window of OpenCode that nobody has touched for a day.
  static let restingWindow = Scene.session(.idle, active: 30).with {
    let window = ProcessRecord.make(
      100, parent: 90, path: opencode.executablePath, cwd: Scene.storefront, terminal: true)
    $0.processes[2] = window
    $0.sessions = [
      .make(
        "a", root: window, harness: .openCode, project: Scene.storefront,
        title: "Checkout redesign", state: .idle, lastActivity: Scene.ago(hours: 30),
        resume: "opencode --session a")
    ]
  }

  static let startingEngines: [Case] = [
    Case(
      "PM2 that runs an engine", .yourCall, withTwo, of: 60,
      in: Scene.leftBehind(leftPM2).serving(below: 60)),
    Case(
      "supervisord that runs one", .yourCall, withTwo, of: 60,
      in: Scene.leftBehind(leftSupervisord).serving(below: 60)),
    Case(
      "forever that runs one", .yourCall, withTwo, of: 60,
      in: Scene.leftBehind(
        .make(60, path: node, arguments: forever.arguments, markers: ofGone)
      ).serving(below: 60)),
    Case(
      "npm that runs one", .yourCall, withTwo,
      in: Scene.leftBehind(leftNPM).serving(below: 200)),
    Case(
      "a script that runs one through a shell", .yourCall, withTwo,
      in: Scene.leftBehind(left, .make(201, parent: 200, path: "/bin/sh")).serving(below: 201)),
    Case(
      "a script that runs one with a single Session in it", .yourCall,
      withEngine + ", and the Session \"Conversation 0\" runs in that.",
      in: Scene.leftBehind(left).serving(1, below: 200)),
    Case(
      "a script that runs one nobody uses", .yourCall, withEngine + ".",
      in: Scene.leftBehind(left).serving(0, below: 200)),
    Case(
      "PM2 that runs two of them, and nobody uses the newer one", .yourCall, withTwo, of: 60,
      in: Scene.leftBehind(leftPM2).serving(0, below: 60, as: 310).serving(below: 60)),
    Case(
      "a Session nobody touched for a day that has started one", .yourCall,
      "No activity for 1d 6h, but the OpenCode server runs in it and may end too, "
        + "and 2 Sessions run in that.", of: 100,
      in: Scene.session(.idle, active: 30, .make(200, parent: 100, path: "/bin/zsh"))
        .serving(below: 200)),
    Case(
      "a Session nobody touched for a day in which somebody has started the shared one", .yourCall,
      "No activity for 1d 6h, but the shared OpenCode service runs in it and may end too, "
        + "and 2 Sessions run in that.", of: 100,
      in: Scene.session(.idle, active: 30, .make(200, parent: 100, path: "/bin/zsh"))
        .serving(below: 200, isShared: true)),
    Case(
      "a window in which npx has started the shared one", .yourCall,
      "No activity for 1d 6h, but the shared OpenCode service runs in it and may end too, "
        + "and 2 Sessions run in that.", of: 100,
      in: restingWindow.with {
        $0.processes.append(
          .make(110, parent: 100, path: node, arguments: ["npm exec opencode serve --service"]))
      }.serving(below: 110, isShared: true)),
    Case(
      "a window that has started one for itself", .yourCall,
      "No activity for 1d 6h, but the OpenCode server runs in it and may end too, "
        + "and 2 Sessions run in that.", of: 100, in: restingWindow.serving(below: 100)),

    // OpenCode starts the shared one for everybody and lets go of it.
    Case(
      "a window that has started the shared one", .canGo, "No activity for 1d 6h.", of: 100,
      in: restingWindow.serving(below: 100, isShared: true)),
    Case(
      "a leftover beside one that the PM2 of a person runs", .canGo, "Its Session ended 5h 2m ago.",
      in: Scene.leftBehind(left, pm2).serving(below: 60)),
  ]
}

extension VerdictScene {
  /// The same Mac with a server of OpenCode that one of its processes has started, and so many
  /// Sessions in that. The first of them is working.
  func serving(
    _ count: Int = 2, below parent: Int32, as pid: Int32 = 300, isShared: Bool = false
  ) -> VerdictScene {
    let root = ProcessRecord.make(
      pid, parent: parent, path: VerdictRulesTests.opencode.executablePath,
      arguments: ["opencode", "serve"] + (isShared ? ["--service"] : []))
    return with {
      $0.processes.append(root)
      $0.engines.append(Engine(root: root.key, harness: .openCode, comesBack: isShared))
      $0.sessions += (0..<count).map { place in
        .make(
          "ses\(place)", root: root, harness: .openCode, title: "Conversation \(place)",
          state: place == 0 ? .working : .idle, lastActivity: Self.now, ownsRoot: false,
          engines: [root])
      }
    }
  }
}
