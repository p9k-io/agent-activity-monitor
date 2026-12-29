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

  private static func left(_ path: String, _ arguments: [String]) -> ProcessRecord {
    .make(
      200, path: path, arguments: arguments, cwd: Scene.storefront, markers: Scene.markerOfGone)
  }
}
