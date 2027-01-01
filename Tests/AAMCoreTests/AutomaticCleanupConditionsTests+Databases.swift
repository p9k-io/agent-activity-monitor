import AAMCore
import Foundation
import Testing

/// No list of databases is ever complete, so a rule also leaves whatever is called like one.
extension AutomaticCleanupConditionsTests {
  /// Programs the app does not know, by the name of the file, the script or the package.
  static let calledLikeDatabases: [(path: String, arguments: [String])] = [
    // Anywhere in the name.
    ("/work/storefront/target/debug/mysqlish", []),
    ("/opt/bin/node", ["node", "/work/node_modules/pglite-tools/index.js"]),
    ("/opt/bin/node", ["node", "tools/fakeredis.mjs"]),
    ("/opt/bin/node", ["node", "/work/node_modules/mongo-in-a-box/dist/cli.js"]),
    ("/opt/bin/postgresd", ["postgresd"]),
    ("/opt/bin/mariadb-embedded", []),
    ("/opt/bin/python3", ["python3", "-m", "pymemcached"]),
    ("/opt/bin/python3", ["python3", "/work/storefront/.venv/bin/rabbitfake"]),
    ("/opt/jdk/bin/java", ["java", "-jar", "/work/lib/embedded-kafka-2.1.0.jar"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/dynamodb-admin"]),
    ("/opt/bin/node", ["node", "tools/FirestoreFake.js"]),
    ("/work/storefront/build/OrdersDatabase", []),
    // The one of Google for messages, as its own script starts it.
    (
      "/opt/jdk/bin/java", ["java", "-jar", "/work/lib/cloud-pubsub-emulator-0.8.38-all.jar"]
    ),
    // As a word of its own.
    ("/opt/bin/node", ["node", "tools/mock-db.mjs"]),
    ("/opt/bin/node", ["node", "tools/mockDb.mjs"]),
    ("/work/storefront/target/debug/kv_server", []),
    ("/work/storefront/target/debug/KVServer", []),
    ("/opt/bin/simple.mq", []),
    ("/opt/bin/python3", ["python3", "jobs/queue.py"]),
    ("/opt/bin/node", ["node", "/work/message-broker/index.js"]),
    ("/opt/bin/node", ["node", "/work/storefront/node_modules/.bin/tsx", "watch", "cache.ts"]),
    ("/opt/bin/node", ["node", "event-store.js"]),
    ("/opt/bin/node", ["npm run storage"]),
    // At the end of a longer one, as most databases have it.
    ("/opt/bin/tidb-server", ["tidb-server", "--store", "unistore"]),
    ("/opt/bin/node", ["node", "/work/node_modules/questdb-local/index.js"]),
    ("/work/storefront/target/debug/OrdersDB", []),
    ("/opt/bin/tikv-server", []),
    ("/opt/jdk/bin/java", ["java", "-cp", "lib/*", "org.apache.rocketmq.broker.BrokerStartup"]),
    // Known ones that have none of these words in their name.
    ("/opt/bin/arangod", ["arangod", "--server.endpoint", "tcp://localhost:8529"]),
    ("/opt/bin/tarantool", ["tarantool", "init.lua"]),
    ("/opt/bin/node", ["node", "/work/node_modules/elasticsearch-local/bin/start.js"]),
    // It waits for files to change, and what it runs meanwhile may keep everything in memory.
    ("/opt/bin/node", ["node", "--watch", "tools/mock-db.mjs"]),
  ]

  @Test(arguments: calledLikeDatabases)
  func `whatever is called like a database is left to a person`(path: String, arguments: [String]) {
    let process = Self.left(path, arguments)
    var mac = WatchedMac(process)

    let judgement = mac.rest(minutes: 8 * 60 + 1)

    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
  }

  /// That holds for the rules only. A person is offered it like anything else.
  @Test(arguments: calledLikeDatabases)
  func `nothing else changes for what is only called like a database`(
    path: String, arguments: [String]
  ) {
    let process = Self.left(path, arguments)
    let scene = Scene.leftBehind(process)

    #expect(ProcessClassifier.standard.kind(of: process) != .database)
    #expect(scene.profiler.canGo.flatMap(\.processes) == [process.key])
  }

  /// What Sessions leave behind every day, and what only has a part of such a word in its name.
  static let calledOtherwise: [(path: String, arguments: [String])] = [
    // These are named after what they work with.
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/postgres-mcp"]),
    (
      "/opt/bin/node",
      ["node", "/work/node_modules/@modelcontextprotocol/server-postgres/dist/index.js"]
    ),
    ("/opt/bin/node", ["npm exec @modelcontextprotocol/server-redis redis://localhost"]),
    ("/opt/bin/node", ["npm exec mongodb-mcp-server@latest"]),
    ("/opt/bin/uvx", ["uvx", "postgres-mcp", "--access-mode=restricted"]),
    ("/opt/bin/python3", ["python3", "/work/.venv/bin/mcp-server-sqlite", "--db-path", "a.db"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/sql-language-server", "up"]),
    ("/opt/bin/postgres-lsp", ["postgres-lsp"]),
    ("/opt/bin/python3", ["python3", "-m", "pytest", "tests/test_db.py"]),
    // Tools of nearly every web project.
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/vite"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/tsc", "--watch"]),
    ("/opt/bin/node", ["node", "/work/node_modules/typescript/lib/tsserver.js"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/next", "dev"]),
    ("/opt/bin/node", ["next-server (v17.0.0)"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/storybook", "dev"]),
    ("/opt/bin/node", ["node", "/work/storefront/.next/build/postcss.js"]),
    (
      "/work/node_modules/@esbuild/darwin-arm64/bin/esbuild",
      ["esbuild", "--service=0.25.0", "--ping"]
    ),
    // A part of a longer word, a folder around it, or something else on the command line.
    ("/opt/bin/node", ["node", "jobs/restore.mjs"]),
    ("/opt/bin/node", ["node", "/work/storefront/server.js"]),
    ("/opt/bin/node", ["node", "jobs/cached.mjs"]),
    ("/opt/bin/dbus-monitor", []),
    ("/opt/bin/adb-lite", []),
    ("/opt/bin/gdb", ["gdb", "--batch", "storefront"]),
    ("/opt/bin/python3", ["python3", "-m", "pdb", "jobs/import.py"]),
    ("/opt/bin/node", ["node", "/work/db/redis/import.mjs"]),
    ("/opt/bin/node", ["node", "jobs/import.mjs", "--from", "redis://localhost/db"]),
    ("/opt/bin/node", ["npm run import -- postgres://localhost/db"]),
  ]

  @Test(arguments: calledOtherwise)
  func `what Sessions leave behind every day still goes`(path: String, arguments: [String]) {
    var mac = WatchedMac(Self.left(path, arguments))

    #expect(mac.rest(minutes: 8 * 60 + 1).ending == [200])
  }

  /// It is what npm has started, and npm ends with it.
  @Test func `one part that is called like a database is enough`() {
    var mac = WatchedMac(
      Self.left("/opt/bin/node", ["npm run dev"]),
      .make(
        201, parent: 200, path: "/opt/bin/node", arguments: ["node", "tools/mock-db.mjs"],
        cwd: Scene.storefront, markers: Scene.markerOfGone))

    let judgement = mac.rest(minutes: 8 * 60 + 1)

    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
  }

  // MARK: Servers nobody knows

  /// Where the name tells nothing either. The first one stands in for servers of Amazon and keeps all
  /// of it in memory.
  static let unknownServers: [(path: String, arguments: [String])] = [
    ("/opt/bin/node", ["node", "/Users/me/.npm/_npx/0a1b2c3d4e5f6071/node_modules/.bin/emulate"]),
    ("/opt/bin/node", ["node", "/work/storefront/node_modules/.bin/emulate"]),
    // The Project is one of an MCP server, and this is none.
    ("/opt/bin/node", ["node", "/work/weather-mcp/node_modules/.bin/emulate"]),
    ("/opt/bin/python3", ["python3", "/work/weather-mcp/.venv/bin/emulate"]),
    ("/opt/bin/node", ["npm exec @upstash/qstash-cli dev"]),
    ("/opt/bin/python3", ["python3", "-m", "moto.server", "-p", "5000"]),
    ("/opt/homebrew/bin/fakecloud", ["fakecloud"]),
    ("/Users/me/go/bin/objects", ["objects", "-p", "9000"]),
    ("/opt/jdk/bin/java", ["java", "-jar", "/opt/objects/objects-3.1.jar"]),
  ]

  /// The two ways to wait for others.
  static let listening: [SocketTable] = [
    SocketTable(listeners: [Listener(pid: 200, port: 4010, reach: .thisMac)]),
    SocketTable(unixListeners: [200]),
  ]

  static let runnerTitles: [(path: String, title: String, name: String)] = [
    (WatchedMac.node, "/opt/bin/npm exec --package pouchdb-server pouchdb-server", "npm"),
    (
      WatchedMac.node, "/opt/bin/node --future-option /work/storefront/node_modules/.bin/emulate",
      "node"
    ),
    (
      "/opt/jdk/bin/java", "/opt/jdk/bin/java -cp -lib org.elasticsearch.launcher.CliToolLauncher",
      "Java"
    ),
    (WatchedMac.node, "/opt/bin/npm exec pouchdb-server", "npm"),
  ]

  static let hiddenPrograms = ambiguousCommands + runnerTitles.map { ($0.path, [$0.title]) }

  static let ambiguousCommands: [(path: String, arguments: [String])] = [
    (WatchedMac.node, ["/opt/bin/npm-cli.js exec pouchdb-server"]),
    (WatchedMac.node, ["node", "/opt/bin/npm-cli.js", "exec", "pouchdb-server"]),
    (WatchedMac.node, ["node", "tools/npx-cli.cjs", "pouchdb-server"]),
    ("/opt/jdk/bin/java", ["/opt/jdk/bin/java @args --watch"]),
    (WatchedMac.node, ["/work/storefront/tools/nodejs --future-option job"]),
    (WatchedMac.node, ["node (npm 10)", "", ""]),
    (WatchedMac.node, ["npm exec node /work/storefront/bin/yarnpkg exec job"]),
    (WatchedMac.node, ["node", "/work/storefront/bin/npx", "job"]),
    ("/opt/bin/python3", ["/work/storefront/shims/python3.14t -m job"]),
    ("/opt/jdk/bin/java", ["java", "@args"]),
    ("/opt/jdk/bin/java", ["java", "-cp", "@args", "HiddenValue.js", "--watch"]),
    ("/opt/jdk/bin/java", ["java", "-jar", "@\u{301}args", "HiddenValue.js", "--watch"]),
    ("/opt/jdk/bin/java", ["java", "--future-option", "@args", "--watch"]),
    ("/opt/jdk/bin/java", ["java", "-d", "example.module", "@args", "--watch"]),
    ("/opt/bin/node", ["node", "--future-option", "/work/storefront/node_modules/.bin/emulate"]),
    ("/opt/bin/node", ["npm exec --future-option emulate"]),
    ("/opt/bin/node", ["node --future-option /work/storefront/node_modules/.bin/emulate"]),
    ("/opt/bin/node", ["npm exec --package objects emulate"]),
    ("/opt/bin/node", ["npm exec --package pouchdb-server pouchdb-server"]),
    ("/opt/jdk/bin/java", ["java", "-cp", "-lib", "org.example.Unknown"]),
    ("/opt/jdk/bin/java", ["java", "--future-option", "--", "org.example.Unknown"]),
    ("/opt/jdk/bin/java", ["java", "-cp", "-lib", "org.elasticsearch.launcher.CliToolLauncher"]),
    ("/opt/bin/node", ["node"]),
    ("/opt/bin/node", ["node", "--", "--", "job"]),
    ("/opt/bin/node", ["node", ""]),
    ("/opt/bin/node", ["node", "https://example.invalid/job"]),
    ("/opt/bin/node", ["node", "-e"]),
    ("/opt/bin/node", ["node", "--eval="]),
    ("/opt/bin/node", ["node", "-e", "--"]),
    ("/opt/bin/node", ["node", "--run", "job"]),
    ("/opt/bin/node", ["node", "/opt/lib/node_modules/npm/bin/npm-cli.js", "exec", "--"]),
    ("/opt/bin/node", ["npm exec npx npx npx node serve.js"]),
    ("/opt/bin/node", ["npm run invalid?task"]),
    ("/opt/bin/zsh", ["zsh", "--emulate", "unknown", "job"]),
    ("/opt/bin/python3", ["python3", "-m", ""]),
    ("/opt/jdk/bin/java", ["java", "-jar", ""]),
    ("/opt/jdk/bin/java", ["java", "--describe-module", "example.module"]),
  ]

  @Test(arguments: listening)
  func `a clearly named database keeps its own reason`(sockets: SocketTable) {
    var package = WatchedMac(Self.left(WatchedMac.node, ["npm exec pouchdb-server"]))
    var launcher = WatchedMac(
      Self.left(
        "/opt/jdk/bin/java", ["java", "-cp", "lib", "org.elasticsearch.launcher.CliToolLauncher"]))
    package.sockets = sockets
    launcher.sockets = sockets
    package.offer = .whatCanGo
    launcher.offer = .whatCanGo
    #expect(package.rest(minutes: 481).obstacles(to: 200) == [.mayBeDatabase])
    #expect(launcher.rest(minutes: 481).obstacles(to: 200) == [.kind(.database)])
  }

  @Test(arguments: runnerTitles)
  func `the runner title gives no later word to display or record`(
    path: String, title: String, name: String
  ) {
    let program = ProgramCatalog.standard.program(of: Self.left(path, [title]))
    #expect(program.label == name)
    #expect(program.recordedName == name)
  }

  @Test(arguments: listening)
  func `a known title and code passed through a runner identify the listener`(sockets: SocketTable)
  {
    for words in [
      ["/opt/bin/vite --port 4010"], ["node (vitest 3)"],
      ["node", "/opt/bin/npx", "node", "-e", "serve()"],
    ] {
      var mac = WatchedMac(Self.left(WatchedMac.node, words))
      mac.offer = .whatCanGo
      mac.sockets = sockets
      #expect(mac.rest(minutes: 481).ending == [200])
      #expect(mac.watched == 480 * 60)
    }
  }

  @Test(arguments: hiddenPrograms, listening)
  func `a hidden listener keeps the dev server that started it`(
    server: (path: String, arguments: [String]), sockets: SocketTable
  ) {
    checkListener(server, sockets, parent: 199, rules: [.idleDevServers], dev: true)
    checkListener(server, sockets, parent: 199, rules: [.leftovers, .idleDevServers], dev: true)
  }

  @Test(arguments: hiddenPrograms, listening)
  func `the leftovers rule leaves a hidden listener alone`(
    server: (path: String, arguments: [String]), sockets: SocketTable
  ) {
    checkListener(server, sockets, parent: 1, rules: [.leftovers])
  }

  @Test(arguments: hiddenPrograms, listening)
  func `both rules leave a hidden listener alone`(
    server: (path: String, arguments: [String]), sockets: SocketTable
  ) {
    checkListener(server, sockets, parent: 1, rules: [.leftovers, .idleDevServers])
  }

  @Test(arguments: hiddenPrograms, listening)
  func `a hidden listener keeps its parent when only leftovers go`(
    server: (path: String, arguments: [String]), sockets: SocketTable
  ) {
    checkListener(server, sockets, parent: 199, rules: [.leftovers])
  }

  @Test(arguments: hiddenPrograms, listening)
  func `a hidden listener keeps its parent with both rules on`(
    server: (path: String, arguments: [String]), sockets: SocketTable
  ) {
    checkListener(server, sockets, parent: 199, rules: [.leftovers, .idleDevServers])
  }

  private func checkListener(
    _ server: (path: String, arguments: [String]), _ sockets: SocketTable, parent: Int32,
    rules: Set<CleanupRule>, dev: Bool = false
  ) {
    var mac = WatchedMac(
      .make(
        200, parent: parent, path: server.path, arguments: server.arguments,
        cwd: Scene.storefront, markers: Scene.markerOfGone))
    if parent == 199 {
      mac.processes.append(
        .make(
          199, path: WatchedMac.node,
          arguments: ["node", dev ? "scripts/dev.mjs" : "jobs/import.mjs"],
          cwd: Scene.storefront, markers: Scene.markerOfGone))
    }
    mac.offer = .whatCanGo
    mac.rules.enabled = rules
    mac.sockets = sockets

    let judgement = mac.rest(minutes: 481)

    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
    if parent == 199 { #expect(judgement.obstacles(to: 199) == [.mayBeDatabase]) }
  }

  @Test(arguments: hiddenPrograms)
  func `a hidden program without a listener is an ordinary leftover`(
    path: String, arguments: [String]
  ) {
    var mac = WatchedMac(Self.left(path, arguments))
    mac.offer = .whatCanGo
    var servers = mac
    servers.rules.enabled = [.idleDevServers]
    let judgement = servers.rest(minutes: 481)
    #expect(judgement.order == nil)
    #expect(judgement.held.isEmpty)
    #expect(mac.rest(minutes: 31).ending == [200])
  }

  @Test func `watching files does not identify a listener behind an unknown option`() {
    var mac = WatchedMac(Self.left(WatchedMac.node, ["node", "--watch", "--future-option", "job"]))
    mac.offer = .whatCanGo
    mac.sockets = Self.listening[0]
    let judgement = mac.rest(minutes: 481)
    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
  }

  @Test(arguments: listening)
  func `the server rule leaves an unresolved watcher alone`(sockets: SocketTable) {
    checkListener(
      (WatchedMac.node, ["node", "--watch", "--", "--"]), sockets, parent: 1,
      rules: [.idleDevServers])
  }

  @Test(arguments: listening)
  func `blank code does not establish what is listening`(sockets: SocketTable) {
    checkListener(
      (WatchedMac.node, ["node", "--eval", "  "]), sockets, parent: 1, rules: [.leftovers])
  }

  @Test(arguments: unknownServers, listening)
  func `a server nobody knows may be a database, whatever it is called`(
    server: (path: String, arguments: [String]), sockets: SocketTable
  ) {
    var mac = WatchedMac(Self.left(server.path, server.arguments))
    mac.sockets = sockets

    let judgement = mac.rest(minutes: 8 * 60 + 1)

    #expect(judgement.order == nil)
    #expect(judgement.obstacles(to: 200) == [.mayBeDatabase])
  }

  @Test(
    arguments: [
      ["node", "--eval=serve()"], ["node", "-e", "serve()"],
      ["node", "--", "server.js"], ["node", "/opt/bin/npx", "tsx", "serve.ts"],
      ["python3", "-c", "serve()"], ["bash", "-c", "serve"], ["zsh", "-c", "serve"],
      ["java", "-cp", "lib", "org.example.Batch", "@args", "--watch"],
      ["node", "/work/storefront/node_modules/.bin/vite"],
    ], listening)
  func `inline code and resolved servers still go after eight hours`(
    words: [String], sockets: SocketTable
  ) {
    var mac = WatchedMac(Self.left("/opt/bin/" + words[0], words))
    mac.offer = .whatCanGo
    mac.sockets = sockets
    #expect(mac.rest(minutes: 481).ending == [200])
    #expect(mac.watched == 480 * 60)
  }

  /// Then it has nothing that others could come back for.
  @Test(arguments: unknownServers)
  func `one that waits for nobody is no server`(path: String, arguments: [String]) {
    var mac = WatchedMac(Self.left(path, arguments))

    #expect(mac.rest(minutes: 31).ending == [200])
  }

  /// Whatever was written or built in the Project is a dev server of it, and what it has in memory
  /// is gone each time somebody starts it anew.
  static let ownServers: [(path: String, arguments: [String])] = [
    (WatchedMac.node, ["/opt/bin/orders.js exec pouchdb-server"]),
    (WatchedMac.node, ["node", "tools/npm-cli-helper.js", "exec", "pouchdb-server"]),
    ("/opt/bin/node", ["node", "server.js"]),
    ("/opt/bin/node", ["node", "/work/storefront/bin/serve-orders"]),
    ("/opt/bin/node", ["node", "-e", "require('http').createServer().listen(4010)"]),
    ("/opt/bin/python3", ["python3", "tools/orders.py"]),
    // It lies elsewhere, and it did not come with a package either.
    ("/opt/bin/node", ["node", "/Users/me/scripts/orders.mjs"]),
    ("/opt/jdk/bin/java", ["java", "-jar", "/work/storefront/build/libs/orders-1.0.jar"]),
    ("/work/storefront/target/debug/orders", []),
    // `go run` builds into a folder of its own.
    ("/private/var/folders/x/T/go-build12/b001/exe/orders", []),
    ("/Users/me/Library/Caches/go-build/0a/0a1b2c3d-d/orders", []),
  ]

  @Test(arguments: ownServers)
  func `a server that was made in the Project goes when it is time`(
    path: String, arguments: [String]
  ) {
    var mac = WatchedMac(Self.left(path, arguments))
    mac.sockets = Self.listening[0]

    #expect(mac.rest(minutes: 8 * 60 + 1).ending == [200])
  }

  static let knownServers: [(path: String, arguments: [String])] = [
    ("/opt/bin/node", ["next-server (v17.0.0)"]),
    ("/opt/bin/node", ["node", "/work/storefront/node_modules/.bin/vite"]),
    ("/opt/bin/node", ["node", "/work/storefront/node_modules/.bin/serve", "dist"]),
    ("/opt/bin/node", ["npm exec @modelcontextprotocol/server-everything"]),
    ("/opt/bin/python3", ["python3", "-m", "http.server"]),
    ("/work/storefront/node_modules/workerd/bin/workerd", ["workerd", "serve", "--binary"]),
    // A part of macOS.
    ("/usr/bin/nc", ["nc", "-l", "8000"]),
  ]

  @Test(arguments: knownServers)
  func `a server the app knows goes when it is time`(path: String, arguments: [String]) {
    var mac = WatchedMac(Self.left(path, arguments))
    mac.sockets = Self.listening[0]

    #expect(mac.rest(minutes: 8 * 60 + 1).ending == [200])
  }

  /// The home folder can be a Project as well, and then everything a person has installed lies in it.
  @Test func `nothing was made in a Project that is the home folder`() {
    let home = "/Users/me"
    var mac = WatchedMac(
      .make(
        200, path: home + "/go/bin/objects", cwd: home, markers: Scene.markerOfGone))
    mac.memory.sessions[Scene.gone]?.project = Project(root: home)
    mac.sockets = Self.listening[0]

    #expect(mac.rest(minutes: 8 * 60 + 1).obstacles(to: 200) == [.mayBeDatabase])
  }

  /// Whoever writes an MCP server has a folder that is called like this.
  @Test(arguments: ["node_modules/.bin/pouchdb-server", "tools/mock-db.mjs"])
  func `a database is left to a person whatever the folder of its Project is called`(
    script: String
  ) {
    var mac = WatchedMac(Self.left("/opt/bin/node", ["node", "/work/weather-mcp/" + script]))

    #expect(mac.rest(minutes: 8 * 60 + 1).obstacles(to: 200) == [.mayBeDatabase])
  }

  private static func left(_ path: String, _ arguments: [String]) -> ProcessRecord {
    .make(
      200, path: path, arguments: arguments, cwd: Scene.storefront, markers: Scene.markerOfGone)
  }
}
