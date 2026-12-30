import Testing

@testable import AAMCore

struct RunnerTitleTests {
  private static let runners = [
    "npm exec", "npm x --", "npm-cli exec --", "npx", "npx-cli", "pnpx",
    "pnpm exec", "pnpm dlx", "yarn exec", "yarn dlx", "yarnpkg workspace web exec",
    "bunx", "bun x", "uv run", "uv tool run", "uv uvx", "uvx", "npx -y",
    "npm exec --package=kit --", "pnpm --filter web exec", "uv run --with kit",
  ]
  private static let installed =
    [
      "npm/bin/npm-cli.js exec --", "npm/bin/npx-cli.js", "pnpm/bin/pnpm.cjs exec",
      "pnpm/bin/pnpx.cjs", "yarn/bin/yarn.js dlx", "corepack/dist/npm.js x",
      "corepack/dist/pnpm.js dlx", "corepack/dist/yarn.js exec",
    ].map { "/opt/lib/node_modules/" + $0 } + [
      "/opt/homebrew/Cellar/yarn/1.22.0/libexec/bin/yarn.js exec",
      "/work/storefront/.yarn/releases/yarn-4.12.0.cjs exec",
    ]

  private static func process(_ title: String, padded: Bool) -> ProcessRecord {
    .make(
      200, path: "/opt/bin/node", arguments: padded ? [title, "", ""] : [title],
      cwd: VerdictScene.storefront, markers: VerdictScene.markerOfGone)
  }

  @Test(arguments: runners + runners.map { "/opt/bin/" + $0 } + installed)
  func `runner titles distinguish Node switches from values without naming them`(runner: String) {
    for padded in [false, true] {
      for (command, kind) in [
        ("node --watch tools/job.js", ProcessKind.devServer),
        ("nodejs --test --watch --test-name-pattern lsp-proxy", .devServer),
        ("node --test --test-name-pattern=__run_server --watch", .devServer),
        ("node --test --watch --test-name-pattern /opt/bin/node", .devServer),
        ("node --watch tools/job.js lsp-proxy", .languageServer),
        ("node --test --test-name-pattern --watch", .other),
        ("node --test -- --watch", .other),
        ("node --require --watch job.js", .other),
        ("node --future-option unknown.js --watch", .other),
        ("node --test --test-name-pattern /opt/bin/vitest", .other),
      ] {
        let process = Self.process("\(runner) \(command)", padded: padded)
        let facts = ProgramCatalog.standard.facts(about: process)
        #expect(facts.kind == kind, "\(command)")
        #expect(facts.watchOnly == (kind == .devServer), "\(command)")
        for name in [facts.program.label, facts.program.recordedName] {
          #expect(!["job.js", "unknown.js", "lsp-proxy", "__run_server", "vitest"].contains(name))
        }
        if case .unresolved = facts.resolution {} else { Issue.record("Expected no script") }
      }
    }
  }

  @Test(arguments: [
    ("npx", "node", "node"), ("/opt/bin/npx", "npx", "npx"),
    ("npm exec --", "node", "node"), ("/opt/bin/npm exec --", "npm", "npm"),
    ("/opt/bin/npm-cli.js exec", "npm-cli.js", "node"),
  ])
  func `the strict reading still supplies both names`(
    runner: String, label: String, recorded: String
  ) {
    let process = Self.process("\(runner) node --watch tools/job.js", padded: true)
    let facts = ProgramCatalog.standard.facts(about: process)
    #expect(facts.program.label == label)
    #expect(facts.program.recordedName == recorded)
  }

  @Test(arguments: [
    "/opt/bin/npm-cli.js exec", "/opt/bin/npx-cli.cjs", "/opt/bin/yarnpkg.js exec",
    "/work/storefront/tools/pnpm.cjs exec", "/opt/bin/npx --unknown",
    "/opt/bin/npx --package", "/opt/bin/npm run", "/opt/bin/yarn run",
    "/opt/bin/pnpm exec --unknown", "npx --unknown", "npm run",
    "/opt/bin/uv run -m", "/opt/bin/uv run --script", "/opt/bin/npx --call",
    "/opt/bin/npx  ", "/work/storefront/tools/npx", "/opt/bin/bun run",
    "/work/storefront/bin/npx", "/opt/lib/node_modules/other/bin/npx",
  ])
  func `a namesake or ambiguous operand cannot introduce Node`(runner: String) {
    let process = Self.process("\(runner) node --watch tools/job.js", padded: false)
    #expect(ProcessClassifier.standard.kind(of: process) == .other)
  }

  private static let rules: [Set<CleanupRule>] = [
    [.leftovers], [.idleDevServers], [.leftovers, .idleDevServers],
  ]

  @Test(arguments: [
    "npx node /opt/bin/tsserver --watch", "/opt/bin/npx node /opt/bin/tsserver --watch",
    "/opt/bin/npm exec -- node --watch /opt/bin/tsserver",
  ])
  func `a known language server still takes precedence over watching`(title: String) {
    let process = Self.process(title, padded: true)
    #expect(ProcessClassifier.standard.kind(of: process) == .languageServer)
  }

  @Test(arguments: runners)
  func `a runner can write its own title`(runner: String) {
    let path = "/opt/bin/" + runner.prefix { $0 != " " }
    for prefix in ["", "/opt/bin/"] {
      for (options, kind) in [
        ("--test --watch --test-name-pattern __run_server", ProcessKind.devServer),
        ("--test --test-name-pattern --watch", .other), ("--test -- --watch", .other),
      ] {
        let title = "\(prefix)\(runner) node \(options)"
        let process = ProcessRecord.make(200, path: String(path), arguments: [title, ""])
        #expect(ProcessClassifier.standard.kind(of: process) == kind, "\(title)")
      }
    }
  }

  @Test(
    arguments: rules,
    [
      SocketTable(), SocketTable(unixListeners: [200]),
      SocketTable(listeners: [Listener(pid: 200, port: 4010, reach: .thisMac)]),
    ])
  func `only the server rule considers nested watchers and leaves listeners alone`(
    enabled: Set<CleanupRule>, sockets: SocketTable
  ) {
    for (title, padded, rule) in [
      ("/opt/bin/npx node --watch tools/job.js", true, CleanupRule.idleDevServers),
      (
        "/opt/bin/npm exec -- node --test --watch --test-name-pattern lsp-proxy", false,
        .idleDevServers
      ),
      ("pnpx node --watch tools/job.js", false, .idleDevServers),
      ("/opt/lib/node_modules/pnpm/bin/pnpm.cjs exec node --test --watch", true, .idleDevServers),
      ("/opt/bin/yarn exec node --test -- --watch", false, .leftovers),
      ("/opt/bin/npx node --test --test-reporter --watch", true, .leftovers),
    ] {
      var mac = WatchedMac(Self.process(title, padded: padded))
      mac.offer = .whatCanGo
      mac.rules.enabled = enabled
      mac.sockets = sockets
      let judgement = mac.rest(minutes: 481)
      if !enabled.contains(rule) {
        #expect(judgement.order == nil)
        #expect(judgement.held.isEmpty)
      } else if sockets.listeners.isEmpty && sockets.unixListeners.isEmpty {
        #expect(judgement.ending == [200])
        #expect(judgement.order?.findings.keys.first == rule)
        #expect(mac.watched == (rule == .idleDevServers ? 480 : 30) * 60)
      } else {
        #expect(judgement.order == nil)
        #expect(judgement.held.first?.rule == rule)
        #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
      }
    }
  }
}
