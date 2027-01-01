import Testing

@testable import AAMCore

struct NodeWatchTests {
  private static let patterns = [
    ["--test", "--test-name-pattern=lsp-proxy"],
    ["--test", "--test-name-pattern", "lsp-proxy"],
    ["--test", "lsp-proxy"],
  ]

  @Test(arguments: [
    ["--test-name-pattern=sample"], ["--test-name-pattern", "sample"], ["sample"],
  ])
  func `custom argument rules see only arguments passed to a script`(words: [String]) {
    var rule = ProcessClassifier.Rule(.testRunner)
    rule.argumentsRequireProgram = ["node"]
    rule.arguments = ["sample"]
    rule.argumentPrefixes = ["--test-name-pattern="]
    let classifier = ProcessClassifier(rules: [rule])
    #expect(classifier.kind(of: Self.process(["node", "--test"] + words)) == .other)
    #expect(classifier.kind(of: Self.process(["node", "tools/run.js"] + words)) == .testRunner)
  }

  @Test(
    arguments: patterns + [
      ["--test-name-pattern", "__run_server", "--test", "spec/*.js"],
      ["--test", "--", "--type=renderer"],
      ["--bench", "--bench-name-pattern", "__run_server"],
      ["--test", "--test-reporter", "lsp-proxy"],
      ["--require", "lsp-proxy"], ["--import", "__run_server"],
      ["--eval", "lsp-proxy"], ["--test", "spec/*.js", "__run_server"],
    ])
  func `Node options and patterns cannot classify a program`(options: [String]) {
    for prefix in [["node"], ["node", "/opt/bin/npx", "node"], ["pnpm", "exec", "node"]] {
      for watch in [[], ["--watch"]] {
        let process = Self.process(prefix + watch + options)
        let facts = ProgramCatalog.standard.facts(about: process)
        #expect(facts.kind == (watch.isEmpty ? .other : .devServer))
        #expect(facts.program.label == "node")
        #expect(facts.program.recordedName == "node")
      }
    }
  }

  @Test(arguments: [
    (["--test", "--test-name-pattern", "__run_server", "--watch"], ProcessKind.devServer),
    (["--watch", "tools/run.js", "lsp-proxy"], .languageServer),
    (["--watch", "tools/run.js", "--type=renderer"], .browserContent),
    (["--watch", "--eval", "run()", "__run_server"], .languageServer),
    (["--watch", "--eval=run()", "lsp-proxy"], .languageServer),
    (["--require", "lsp-proxy", "--watch", "tools/run.js"], .devServer),
    (["--watch", "node_modules/.bin/vitest", "--test"], .testRunner),
  ])
  func `only the program and its own arguments can outrank watching`(
    words: [String], kind: ProcessKind
  ) {
    for prefix in [["node"], ["node", "/opt/bin/npx", "node"]] {
      #expect(ProcessClassifier.standard.kind(of: Self.process(prefix + words)) == kind)
    }
  }

  @Test(arguments: [SocketTable()] + listeners, rules)
  func `equivalent test patterns select the same rule and protect unresolved listeners`(
    sockets: SocketTable, enabled: Set<CleanupRule>
  ) {
    for options in Self.patterns {
      let process = Self.process(["node", "--watch"] + options)
      let facts = ProgramCatalog.standard.facts(about: process)
      if case .unresolved = facts.resolution {} else { Issue.record("Expected no script") }
      var mac = WatchedMac(process)
      mac.sockets = sockets
      mac.offer = .whatCanGo
      mac.rules.enabled = enabled
      let judgement = mac.rest(minutes: 481)
      if !enabled.contains(.idleDevServers) {
        #expect(judgement.order == nil)
        #expect(judgement.held.isEmpty)
      } else if sockets.listeners.isEmpty && sockets.unixListeners.isEmpty {
        #expect(judgement.ending == [200])
        #expect(judgement.order?.findings.keys.first == .idleDevServers)
        #expect(mac.watched == 480 * 60)
      } else {
        #expect(judgement.order == nil)
        #expect(judgement.held.first?.rule == .idleDevServers)
        #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
      }
    }
  }

  @Test(arguments: [
    ["--test"], ["--bench"], ["--trace-opt"], ["--trace-deopt"],
    ["--test", "--test-reporter", "spec", "--test-only"],
    ["--test-reporter=spec", "--test", "--test-reporter-destination", "report.js"],
    ["--test", "--import", "setup.js", "--test-name-pattern", "private.js"],
  ])
  func `mode switches preserve watching without naming a pattern`(options: [String]) {
    for prefix in [["node"], ["node", "/opt/bin/npx", "node"], ["pnpm", "exec", "node"]] {
      for flags in [options + ["--watch"], ["--watch"] + options] {
        let process = Self.process(prefix + flags + ["tools/private.js"])
        let facts = ProgramCatalog.standard.facts(about: process)
        #expect(facts.kind == .devServer)
        #expect(facts.program.label == "node")
        #expect(facts.program.recordedName == "node")
        if case .unresolved = facts.resolution {} else { Issue.record("Expected no script") }
      }
    }
  }

  @Test(arguments: [
    ["--test", "--", "--watch"], ["--test", "pattern.js", "--watch"],
    ["--test", "--test-reporter", "--watch"], ["--test", "--test-name-pattern=--watch"],
    ["--test", "--future-option", "--watch"], ["--future-option", "--watch"],
    ["--test", "-e", "--watch"], ["--bench", "--", "private.js"],
  ])
  func `watch detection stops at values and ambiguous boundaries`(options: [String]) {
    let facts = ProgramCatalog.standard.facts(about: Self.process(["node"] + options))
    #expect(facts.kind == .other)
    #expect(facts.program.label == "node")
    if case .unresolved = facts.resolution {} else { Issue.record("Expected no script") }
  }

  @Test(arguments: rules)
  func `a test watcher without sockets waits for the server rule`(enabled: Set<CleanupRule>) {
    for flags in [["--test", "--watch"], ["--watch", "--test"]] {
      var mac = WatchedMac(Self.process(["node"] + flags))
      mac.offer = .whatCanGo
      mac.rules.enabled = enabled
      let judgement = mac.rest(minutes: 481)
      if enabled.contains(.idleDevServers) {
        #expect(judgement.ending == [200])
        #expect(mac.watched == 480 * 60)
      } else {
        #expect(judgement.order == nil)
        #expect(judgement.held.isEmpty)
      }
    }
  }

  @Test(
    arguments: [
      ("node_modules/.bin/emulate", true), ("/opt/bin/emulate", true),
      ("node_modules/.bin/vite", false), ("bin/emulate", false), ("tools/orders.js", false),
    ], listeners)
  func `watching alone cannot identify an installed listener`(
    sample: (String, Bool), sockets: SocketTable
  ) {
    let (script, needsReview) = sample
    for words in [["node", "--watch", script], ["node", script, "--watch"]] {
      var mac = WatchedMac(Self.process(words))
      mac.offer = .whatCanGo
      mac.rules.enabled = [.idleDevServers]
      mac.sockets = sockets
      let judgement = mac.rest(minutes: 481)
      if needsReview {
        #expect(judgement.order == nil)
        #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
      } else {
        #expect(judgement.ending == [200])
        #expect(mac.watched == 480 * 60)
      }
    }
  }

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
