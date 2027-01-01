import Testing

@testable import AAMCore

struct NodeTitleTests {
  private static func process(_ title: String, padded: Bool = false) -> ProcessRecord {
    .make(
      200, path: "/opt/bin/node", arguments: padded ? [title, "", ""] : [title],
      cwd: VerdictScene.storefront, markers: VerdictScene.markerOfGone)
  }

  @Test(arguments: [
    "--test --watch --test-name-pattern lsp-proxy",
    "--test --test-skip-pattern __run_server --watch",
    "--test --test-reporter spec --watch -- node_modules/.bin/vite",
    "--watch --bench --bench-name-pattern=__run_server",
    "--watch --test -- --type=renderer",
    "--test --watch --test-name-pattern /opt/bin/node",
    "--require lsp-proxy --watch --test private.js",
  ])
  func `a test watcher in a title gives no pattern to a rule or a name`(options: String) {
    for runner in ["node", "nodejs", "/opt/bin/node", "/opt/bin/nodejs"] {
      for padded in [true, false] {
        let process = Self.process("\(runner) \(options)", padded: padded)
        let facts = ProgramCatalog.standard.facts(about: process)
        #expect(facts.kind == .devServer)
        #expect(facts.watchOnly)
        #expect(facts.program.recordedName == "node")
        #expect(["node", "nodejs"].contains(facts.program.label))
        if case .unresolved = facts.resolution {} else { Issue.record("Expected no script") }
      }
    }
  }

  @Test(arguments: [
    "--test --test-reporter --watch", "--test -- --watch", "--test pattern.js --watch",
    "--test --test-name-pattern watch", "--require --watch job.js", "--future-option --watch",
    "--eval lsp-proxy", "--eval=__run_server", "--test --test-name-pattern node_modules/.bin/vite",
  ])
  func `values and patterns in a title are neither switches nor programs`(options: String) {
    for runner in ["node", "/opt/bin/node", "/opt/bin/nodejs"] {
      #expect(ProcessClassifier.standard.kind(of: Self.process("\(runner) \(options)")) == .other)
    }
  }

  @Test(arguments: [
    ("node /opt/bin/vite build", ProcessKind.other),
    ("node /opt/bin/vitest", .testRunner),
    ("node tools/job.js __run_server", .languageServer),
    ("/opt/bin/node --watch --require lsp-proxy tools/job.js", .devServer),
    ("/opt/bin/node --watch tools/job.js __run_server", .languageServer),
    ("node --watch --eval=run() --type=renderer", .browserContent),
    ("npm exec node --watch --test --test-name-pattern lsp-proxy", .devServer),
    ("/opt/bin/node.js --watch lsp-proxy", .other),
  ])
  func `title rules respect the argument boundary of the inner program`(
    title: String, kind: ProcessKind
  ) {
    #expect(ProcessClassifier.standard.kind(of: Self.process(title, padded: true)) == kind)
  }

  @Test(arguments: [
    "--watch tools/job.js sample", "--watch --eval run() sample", "--eval=run() sample",
    "--require setup.js tools/job.js sample",
  ])
  func `a custom rule sees only application arguments in a title`(words: String) {
    var rule = ProcessClassifier.Rule(.languageServer)
    rule.arguments = ["sample"]
    rule.argumentPrefixes = ["--test-name-pattern="]
    let classifier = ProcessClassifier(rules: [rule])
    for runner in ["node", "/opt/bin/node", "/opt/bin/nodejs"] {
      #expect(classifier.kind(of: Self.process("\(runner) \(words)")) == .languageServer)
      for options in ["--test sample", "--test --test-name-pattern=sample", "-e sample"] {
        #expect(classifier.kind(of: Self.process("\(runner) \(options)")) == .other)
      }
    }
    #expect(classifier.kind(of: Self.process("/opt/bin/npm exec sample")) == .other)
    #expect(classifier.kind(of: Self.process("/opt/bin/vite sample")) == .languageServer)
  }

  @Test(arguments: [
    SocketTable(), SocketTable(unixListeners: [200]),
    SocketTable(listeners: [Listener(pid: 200, port: 4010, reach: .thisMac)]),
  ])
  func `a title filter cannot shorten the wait or release a listener`(sockets: SocketTable) {
    let title = "/opt/bin/node --test --watch --test-name-pattern lsp-proxy"
    var mac = WatchedMac(Self.process(title, padded: true))
    mac.offer = .whatCanGo
    mac.rules.enabled = [.leftovers, .idleDevServers]
    mac.sockets = sockets
    let judgement = mac.rest(minutes: 481)
    if sockets.listeners.isEmpty && sockets.unixListeners.isEmpty {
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
