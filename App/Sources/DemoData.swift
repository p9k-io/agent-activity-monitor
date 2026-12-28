#if DEBUG
  import AAMCore
  import Foundation

  /// What the demo is about: made-up Sessions and processes, ports and Cleanups.
  nonisolated enum DemoData {
    private static let storefront = "/Users/demo/work/storefront"
    private static let api = "/Users/demo/work/api"
    private static let node = "/opt/bin/node"
    private static let filesServer = ["node", "/opt/tools/files-mcp/server.js"]
    private static let simulator = "/Library/Developer/CoreSimulator/Runtime/"
    private static let webContent =
      "/System/Library/Frameworks/WebKit.framework/XPCServices/"
      + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"
    private static let virtualMachine =
      "/System/Library/Frameworks/Virtualization.framework/XPCServices/"
      + "com.apple.Virtualization.VirtualMachine"

    private static let processes: [DemoProcess] = [
      DemoProcess(pid: 1, parent: 0, path: "/sbin/launchd", megabytes: 20, hours: 10.8, user: 0),
      // The terminal all of the Sessions run in.
      DemoProcess(
        pid: 100_010, path: "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal",
        megabytes: 120, hours: 10.7, cpu: 3, isInDock: true),
      DemoProcess(
        pid: 100_011, parent: 100_010, path: "/bin/zsh", arguments: ["-zsh"], folder: storefront,
        megabytes: 4, hours: 3.1, idle: 3, hasTerminal: true),
      DemoProcess(
        pid: 100_012, parent: 100_010, path: "/bin/zsh", arguments: ["-zsh"], folder: storefront,
        megabytes: 4, hours: 10.6, idle: 10.5, hasTerminal: true),
      DemoProcess(
        pid: 100_013, parent: 100_010, path: "/bin/zsh", arguments: ["-zsh"], folder: api,
        megabytes: 4, hours: 10.5, idle: 10.4, hasTerminal: true),
      // A working Session with a test run, a dev server and a server that was started twice.
      DemoProcess(
        pid: 100_100, parent: 100_011, path: "/opt/bin/claude", folder: storefront, megabytes: 410,
        hours: 3, cpu: 12, hasTerminal: true),
      DemoProcess(
        pid: 100_101, parent: 100_100, path: node, arguments: filesServer, folder: storefront,
        megabytes: 64, hours: 1, idle: 0.4),
      DemoProcess(
        pid: 100_105, parent: 100_100, path: node, arguments: filesServer, folder: storefront,
        megabytes: 61, hours: 3, idle: 2.9),
      DemoProcess(
        pid: 100_102, parent: 100_100, path: node, arguments: ["node", "node_modules/.bin/vite"],
        folder: storefront, megabytes: 220, hours: 2, cpu: 3, reads: 0.4),
      DemoProcess(
        pid: 100_103, parent: 100_102, path: "/opt/bin/esbuild", folder: storefront, megabytes: 38,
        hours: 2, cpu: 2.5),
      DemoProcess(
        pid: 100_104, parent: 100_100, path: node, arguments: ["node", "node_modules/.bin/vitest"],
        folder: storefront, megabytes: 510, hours: 0.2, cpu: 184, reads: 3, writes: 9),
      // A Session that was opened in the morning and not used since the day before yesterday.
      DemoProcess(
        pid: 100_200, parent: 100_012, path: "/opt/bin/codex", folder: storefront, megabytes: 360,
        hours: 10.5, idle: 10.4, hasTerminal: true),
      DemoProcess(
        pid: 100_201, parent: 100_200, path: node, arguments: filesServer, folder: storefront,
        megabytes: 58, hours: 10.5, idle: 10.4),
      // A Session that has been waiting for an answer since the morning.
      DemoProcess(
        pid: 100_300, parent: 100_013, path: "/opt/bin/claude", folder: api, megabytes: 395,
        hours: 10.4, idle: 9.6, hasTerminal: true),
      DemoProcess(
        pid: 100_301, parent: 100_300, path: node,
        arguments: ["node", "/opt/tools/search-mcp/server.js"], folder: api, megabytes: 71,
        hours: 10.4, idle: 9.6),
      // Left behind by a Session that ended.
      DemoProcess(
        pid: 100_400, path: node, arguments: ["node", "scripts/dev.mjs"], folder: api,
        megabytes: 180, hours: 9, idle: 5),
      DemoProcess(
        pid: 100_401, path: "/opt/bin/redis-server", folder: api, megabytes: 24, hours: 9, idle: 5),
      // Waits for the next build, in no Project.
      DemoProcess(
        pid: 100_450, path: "/opt/jdk/bin/java",
        arguments: ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "9.2"],
        folder: "/Users/demo/.gradle/daemon/9.2", megabytes: 640, hours: 7, idle: 5),
      // Induced load, and something that has nothing to do with any Session.
      DemoProcess(
        pid: 100_500, path: "/usr/libexec/launchd_sim", megabytes: 12, hours: 5, cpu: 2.5),
      DemoProcess(
        pid: 100_501, parent: 100_500, path: simulator + "backboardd", megabytes: 150, hours: 5,
        cpu: 96),
      DemoProcess(
        pid: 100_502, parent: 100_500, path: simulator + "SpringBoard", megabytes: 420, hours: 5,
        cpu: 212, writes: 1),
      DemoProcess(pid: 100_600, path: webContent, megabytes: 310, hours: 10.2, cpu: 99),
      DemoProcess(pid: 100_601, path: webContent, megabytes: 290, hours: 10.2, cpu: 98),
      DemoProcess(pid: 100_602, path: webContent, megabytes: 120, hours: 2, cpu: 41),
      DemoProcess(
        pid: 100_700, path: virtualMachine, megabytes: 2100, hours: 10.6, cpu: 58, reads: 1,
        writes: 5),
      DemoProcess(
        pid: 100_800, path: "/System/Library/Frameworks/CoreServices.framework/mds_stores",
        megabytes: 240, hours: 10.8, cpu: 131, user: 0),
    ]

    private static let checkout = SessionID(harness: .claudeCode, value: "demo-checkout")

    private static let sessions = [
      DemoSession(
        id: checkout, root: 100_100, project: Project(root: storefront),
        title: "Checkout redesign", state: .working, location: "Shop › checkout"),
      DemoSession(
        id: SessionID(harness: .codex, value: "demo-flaky"), root: 100_200,
        project: Project(root: storefront), title: "Fix flaky tests", state: .idle, idle: 50,
        location: "Shop › tests"),
      DemoSession(
        id: SessionID(harness: .claudeCode, value: "demo-limiter"), root: 100_300,
        project: Project(root: api), title: "Rate limiter", state: .waiting, idle: 9.6,
        location: "API › limiter"),
    ]

    static let scene: DemoScene = {
      let now = DemoHistory.now
      var scene = DemoScene(processes: processes, sessions: sessions)
      scene.inducedLoad = [
        InducedLoad(
          id: "simulator:demo", kind: .simulator(device: "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"),
          title: "iOS Simulator · Phone 99 Pro",
          program: Program(name: "Simulator", part: "Phone 99 Pro", recordedName: "Simulator"),
          processes: scene.keys(100_500, 100_501, 100_502)),
        InducedLoad(
          id: "web-content:demo", kind: .webContent(application: "com.example.terminal"),
          title: "Web content of Example Terminal",
          program: Program(
            name: "Example Terminal", part: "page", recordedName: "Example Terminal"),
          processes: scene.keys(100_600, 100_601, 100_602)),
        InducedLoad(
          id: "virtual-machine:demo", kind: .virtualMachine(tool: "Docker Desktop"),
          title: "Virtual machine of Docker Desktop",
          program: Program(
            name: "Docker Desktop", part: "virtual machine", recordedName: "Docker Desktop"),
          processes: scene.keys(100_700)),
      ]
      scene.listeners = [
        Listener(pid: 100_102, port: 5173, reach: .thisMac),
        Listener(pid: 100_400, port: 4000, reach: .network),
        Listener(pid: 100_401, port: 6379, reach: .thisMac),
      ]
      scene.past.ended = [
        (
          SessionID(harness: .claudeCode, value: "demo-ended"),
          Memory.PastSession(
            project: Project(root: api), title: "Import job", markers: [:],
            lastSeenAt: now - 3 * 3600, endedAt: now - 3 * 3600),
          left: [100_400, 100_401]
        )
      ]
      scene.past.requests = requests(in: scene, now: now)
      scene.past.journal = [
        CleanupRecord(
          id: "demo-morning", at: now - 10.4 * 3600, cause: .rule(.leftovers), things: 3,
          programs: ["node", "esbuild", "MCP server"],
          outcome: CleanupRequest.Outcome(ended: 7, endedByForce: 0, survived: 0, refused: 0),
          heldBytes: 412 << 20, usedBefore: nil, usedAfter: nil),
        CleanupRecord(
          id: "demo-tests", at: now - 7000, cause: .request("demo0001"), things: 1,
          programs: ["vitest"],
          outcome: CleanupRequest.Outcome(ended: 3, endedByForce: 0, survived: 0, refused: 0),
          heldBytes: 530 << 20, usedBefore: nil, usedAfter: nil),
      ]
      return scene
    }()

    /// Cleanup requests about the made-up processes: two that were decided and two that wait.
    private static func requests(in scene: DemoScene, now: Date) -> [CleanupRequest] {
      [
        CleanupRequest(
          id: "demo0001", createdAt: now - 7200, requester: checkout,
          reason: "The test run is over, its watcher can go.", targets: scene.keys(100_104),
          status: .done, decidedAt: now - 7000,
          outcome: CleanupRequest.Outcome(ended: 3, endedByForce: 0, survived: 0, refused: 0)),
        CleanupRequest(
          id: "demo0002", createdAt: now - 5400, requester: nil,
          reason: "Free memory before the build.", targets: scene.keys(100_300), status: .denied,
          decidedAt: now - 5300),
        CleanupRequest(
          id: "demo0003", createdAt: now - 240, requester: checkout,
          reason: "The dev server was only needed for the preview, which is done.",
          targets: scene.keys(100_102)),
        CleanupRequest(
          id: "demo0004", createdAt: now - 60, requester: nil,
          reason: "Clean up before the nightly build.", targets: scene.keys(100_300)),
      ]
    }
  }
#endif
