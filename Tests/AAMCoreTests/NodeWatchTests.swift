import Testing

@testable import AAMCore

struct NodeWatchTests {
  private static func process(_ words: [String]) -> ProcessRecord {
    .make(
      200, path: WatchedMac.node, arguments: words, cwd: VerdictScene.storefront,
      markers: VerdictScene.markerOfGone)
  }

  @Test(arguments: [
    ["node", "--watch", "tools/orders.js"],
    ["node", "--import", "hidden.js", "--watch", "-r", "private.js", "--", "tools/orders.js"],
    ["node", "--watch", "--watch-path", "src", "tools/orders.js"],
    ["node", "/opt/bin/npx", "node", "--watch", "tools/orders.js"],
    [
      "node", "/opt/lib/node_modules/npm/bin/npm-cli.js", "exec", "--", "node", "--watch",
      "tools/orders.js",
    ],
    ["pnpm", "exec", "node", "--watch", "tools/orders.js"],
    ["node", "tools/orders.js", "--watch"],
    ["node", "tools/orders.js", "--watch=src"],
  ])
  func `a watcher keeps the name of its script`(words: [String]) {
    let facts = ProgramCatalog.standard.facts(about: Self.process(words))
    #expect(facts.kind == .devServer)
    #expect(facts.program.label == "orders.js")
    #expect(facts.program.recordedName == "node")
  }

  @Test(arguments: [
    (["node", "--", "--watch", "hidden.js"], "--watch"),
    (["node", "--require", "watch", "tools/orders.js"], "orders.js"),
    (["node", "--require=--watch", "tools/orders.js"], "orders.js"),
    (["node", "--watch-path", "src", "tools/orders.js"], "orders.js"),
    (["node", "--watch-preserve-output", "tools/orders.js"], "orders.js"),
    (["node", "--require", "--watch", "hidden.js"], "node"),
    (["node", "--eval", "--watch", "hidden.js"], "node"),
    (["node", "-e", "watch"], "node"),
    (["node", "--eval=serve()"], "node"),
    (["node", "/opt/bin/npx", "node", "--", "--watch", "hidden.js"], "--watch"),
  ])
  func `option values and literal file names are not switches`(words: [String], label: String) {
    let facts = ProgramCatalog.standard.facts(about: Self.process(words))
    #expect(facts.kind == .other)
    #expect(facts.program.label == label)
    #expect(facts.program.recordedName == "node")
  }

  @Test(arguments: [
    ["node", "--watch", "-e", "serve()"],
    ["node", "--eval=serve()", "--watch"],
    ["node", "--eval", "serve()", "--", "--watch"],
    ["node", "/opt/bin/npx", "node", "--watch", "--eval=serve()"],
  ])
  func `inline code keeps its own identity when watching`(words: [String]) {
    let facts = ProgramCatalog.standard.facts(about: Self.process(words))
    #expect(facts.kind == .devServer)
    #expect(facts.program.label == "node")
    #expect(facts.program.recordedName == "node")
    guard case .inlineCode = facts.resolution else {
      Issue.record("Expected explicit inline code")
      return
    }
  }

  @Test(arguments: [
    ("node_modules/.bin/vitest", ProcessKind.testRunner),
    ("node_modules/.bin/tsserver", .languageServer),
    ("tools/weather-mcp.js", .mcpServer),
    ("node_modules/.bin/azurite", .database),
  ])
  func `the more specific kind wins over watching`(script: String, kind: ProcessKind) {
    #expect(ProcessClassifier.standard.kind(of: Self.process(["node", "--watch", script])) == kind)
  }

  private static let listeners = [
    SocketTable(listeners: [Listener(pid: 200, port: 4010, reach: .thisMac)]),
    SocketTable(unixListeners: [200]),
  ]
  private static let rules: [Set<CleanupRule>] = [
    [.leftovers], [.idleDevServers], [.leftovers, .idleDevServers],
  ]

  @Test(arguments: [SocketTable()] + listeners, rules)
  func `only the dev server rule takes a watcher after eight hours`(
    sockets: SocketTable, enabled: Set<CleanupRule>
  ) {
    for watches in [false, true] {
      let words = watches ? ["node", "--watch", "tools/orders.js"] : ["node", "tools/orders.js"]
      var mac = WatchedMac(Self.process(words))
      mac.sockets = sockets
      mac.offer = .whatCanGo
      mac.rules.enabled = enabled
      let judgement = mac.rest(minutes: 481)
      if enabled.contains(watches ? .idleDevServers : .leftovers) {
        #expect(judgement.ending == [200])
        let listens = !sockets.listeners.isEmpty || !sockets.unixListeners.isEmpty
        #expect(mac.watched == (watches || listens ? 480 : 30) * 60)
      } else {
        #expect(judgement.order == nil)
        #expect(judgement.held.isEmpty)
      }
    }
  }

  @Test(arguments: listeners, rules)
  func `watching cannot release an unresolved listener or a database`(
    sockets: SocketTable, enabled: Set<CleanupRule>
  ) {
    for script in ["tools/npm-cli.js", "tools/mock-db.mjs", "node_modules/.bin/azurite"] {
      var mac = WatchedMac(Self.process(["node", "--watch", script]))
      mac.sockets = sockets
      mac.offer = .whatCanGo
      mac.rules.enabled = enabled
      let judgement = mac.rest(minutes: 481)
      #expect(judgement.order == nil)
      if enabled.contains(.idleDevServers), !script.hasSuffix("azurite") {
        #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
      }
    }
  }
}
