/// What a process is there for, as far as its name and arguments tell.
public enum ProcessKind: String, Sendable, Codable, CaseIterable {
  /// A window of a Session, or the server its Harness runs for one window or for several.
  case harness
  case mcpServer
  /// A development server or a watcher: something that keeps running and waits.
  case devServer
  case languageServer
  case testRunner
  /// A browser's renderer, GPU or network helper.
  case browserContent
  case simulator
  /// A virtual machine, or what starts one and keeps it alive.
  case virtualMachine
  /// A command that builds images or controls containers. What runs inside may outlive it, and
  /// nobody can tell from here who uses it.
  case container
  /// Keeps data or messages that other programs come back for.
  case database
  /// Waits for the next build to make it faster.
  case buildServer
  case other
}

/// Tells the kind of a process from a list of rules. The first rule that matches wins.
public struct ProcessClassifier: Sendable {
  /// One way to recognise a kind. A rule matches when any of its conditions holds.
  public struct Rule: Sendable {
    public var kind: ProcessKind
    /// The executable, or the script an interpreter or a package runner was asked to run.
    public var programs: Set<String> = []
    /// The executable alone, written as its file is. A script of the same name does not count.
    public var executables: Set<String> = []
    /// What Java or .NET was asked to run: a class, a library, or the first two parts of a
    /// class's package, `org.elasticsearch`.
    public var hosted: Set<String> = []
    /// What the command line runs, by the name a person would know it by: a program, the package a
    /// script came with, a class. With it come the commands that make it one of this kind, such as
    /// `dev` for `prisma dev`, and none when it always is one. A command counts only where the
    /// program looks for it, so `prisma migrate dev` is something else.
    public var jobs: [String: Set<String>] = [:]
    public var pathContains: [String] = []
    public var namePrefixes: [String] = []
    public var nameContains: [String] = []
    /// A whole word in the executable name or in the name of the script being run.
    public var words: [String] = []
    /// The same, and also the end of a longer word: `db` in `questdb`.
    public var wordEndings: [String] = []
    /// Any text in the executable name or in the name of the script being run.
    public var textContains: [String] = []
    /// An argument after the program.
    public var arguments: Set<String> = []
    public var argumentPrefixes: [String] = []
    /// When not empty, `arguments` and `argumentPrefixes` count only for these programs.
    public var argumentsRequireProgram: Set<String> = []
    /// Whether everything in the list of programs that run virtual machines or look after them is one
    /// of this kind.
    var hasVirtualMachines = false
    /// Also consider the interpreter's own watch switch.
    var checksNodeWatch = false

    public init(_ kind: ProcessKind) {
      self.kind = kind
    }
  }

  public let rules: [Rule]

  public init(rules: [Rule]) {
    self.rules = rules
  }

  public func kind(of process: ProcessRecord) -> ProcessKind {
    classification(of: process).kind
  }

  /// A watch switch decides how long to wait, but says nothing about what is listening.
  func classification(of process: ProcessRecord) -> (kind: ProcessKind, watchOnly: Bool) {
    let shape = CommandShape(process)
    var watches = false
    for rule in rules {
      guard rule.hasVirtualMachines && VirtualMachineProgram(process) != nil || shape.matches(rule)
      else { continue }
      if rule.checksNodeWatch {
        watches = true
        continue
      }
      return watches ? (.devServer, rule.kind == .other) : (rule.kind, false)
    }
    return watches ? (.devServer, true) : (.other, false)
  }
}

extension ProcessClassifier {
  /// The rules shipped with the app. To teach it a new tool, add to the lists here.
  public static let standard = ProcessClassifier(rules: [
    simulator,
    rule(.browserContent) {
      $0.namePrefixes = ["com.apple.WebKit."]
      // Chromium 157 put another word in front of the job of each helper.
      $0.nameContains = [
        "Helper (Renderer)", "Helper (GPU)", "Helper (Aperitif Renderer)", "Helper (Aperitif GPU)",
      ]
      $0.programs = ["chrome-headless-shell"]
      $0.argumentPrefixes = ["--type=renderer", "--type=gpu-process"]
    },
    rule(.virtualMachine) { $0.hasVirtualMachines = true },
    // Before every rule about arguments: `docker run -w /app` does not watch anything, and
    // `docker exec web biome lsp-proxy` is no language server.
    rule(.container) {
      $0.executables = [
        "docker", "docker-compose", "docker-buildx", "podman", "nerdctl", "container", "act",
      ]
    },
    rule(.database) {
      $0.executables = [
        "postgres", "mysqld", "mariadbd", "redis-server", "valkey-server", "mongod", "minio",
        "memcached", "etcd", "influxd", "influxdb3", "meilisearch", "typesense-server", "qdrant",
        "weaviate", "nats-server", "mosquitto", "sqld", "rqlited", "keydb-server", "rustfs", "nsqd",
        "beanstalkd", "lavinmq", "convex-local-backend", "fake-gcs-server",
      ]
      // A test that brings its own has it in a file with the version in its name.
      $0.namePrefixes = ["weaviate-", "mongod-"]
      $0.hosted = [
        "org.elasticsearch", "org.opensearch", "org.neo4j", "com.neo4j", "CassandraDaemon",
        "kafka.Kafka", "QuorumPeerMain", "DynamoDBLocal", "cloud-firestore-emulator",
        "firebase-database-emulator",
      ]
    },
    // The same program is also the command that talks to a server.
    rule(.database) {
      $0.programs = ["clickhouse-server", "clickhouse-keeper"]
      $0.arguments = ["server", "--server", "keeper", "--keeper"]
      $0.argumentsRequireProgram = ["clickhouse"]
    },
    rule(.database) {
      $0.arguments = ["start", "start-single-node", "demo"]
      $0.argumentsRequireProgram = ["cockroach"]
    },
    rule(.database) {
      $0.arguments = ["emulators:start", "emulators:exec"]
      $0.argumentsRequireProgram = ["firebase"]
    },
    // What a program is written against on this Mac. Many of these keep everything in memory unless
    // they are told where to put it.
    rule(.database) {
      $0.jobs = [
        "pglite-server": [], "@electric-sql/pglite-socket": [], "prisma": ["dev"],
        // What Prisma leaves in the background.
        "@prisma/dev": [], "@prisma/composer-prisma-cloud/postgres-main": [],
        "@prisma/composer-prisma-cloud/buckets-main": [],
        "surreal": ["start"], "turso": ["dev"], "dolt": ["sql-server"], "pocketbase": ["serve"],
        "chroma": ["run"], "chromadb": ["run"], "spacetimedb-standalone": ["start"],
        "weed": ["server", "mini", "master", "volume", "filer", "s3"], "garage": ["server"],
        "vault": ["server"], "bao": ["server"], "consul": ["agent"],
      ]
    },
    // Messages, and work that waits for somebody to do it.
    rule(.database) {
      $0.jobs = [
        "temporal": ["server"], "inngest": ["dev", "start"], "inngest-cli": ["dev", "start"],
        "restate-server": [], "@restatedev/restate-server": [], "activemq": ["start"],
        "Artemis": ["run"], "PulsarStandaloneStarter": [], "PulsarBrokerStarter": [],
      ]
    },
    // What stands in for a service somewhere else.
    rule(.database) {
      $0.jobs = [
        "azurite": [], "azurite-blob": [], "azurite-queue": [], "azurite-table": [],
        "moto_server": [], "localstack": ["start"], "dynalite": [], "kinesalite": [],
        "elasticmq-server": [],
      ]
    },
    // Erlang runs RabbitMQ: `beam.smp … -s rabbit boot`.
    rule(.database) {
      $0.arguments = ["rabbit"]
      $0.argumentsRequireProgram = ["beam.smp"]
    },
    rule(.buildServer) {
      $0.executables = ["VBCSCompiler"]
      $0.hosted = ["VBCSCompiler", "GradleDaemon", "KotlinCompileDaemon", "bazel"]
      $0.textContains = ["/nx/src/daemon/server/", "/nx/dist/src/daemon/server/"]
    },
    rule(.buildServer) {
      // Without it MSBuild runs one build and ends.
      $0.argumentPrefixes = ["/nodemode:", "-nodemode:"]
      $0.argumentsRequireProgram = ["MSBuild", "msbuild"]
    },
    rule(.buildServer) {
      $0.arguments = ["daemon"]
      $0.argumentsRequireProgram = ["turbo"]
    },
    rule(.buildServer) {
      // Maven is started by the same class, and ends with its build.
      $0.argumentPrefixes = ["-Dmvnd."]
      $0.argumentsRequireProgram = ["org.codehaus.plexus.classworlds.launcher.Launcher"]
    },
    mcpServer,
    rule(.languageServer) {
      $0.programs = [
        "tsserver", "typescript-language-server", "rust-analyzer", "gopls", "sourcekit-lsp",
        "pyright-langserver", "eslint_d", "vscode-eslint-language-server", "lua-language-server",
      ]
      $0.arguments = ["__run_server", "lsp-proxy"]
    },
    rule(.languageServer) {
      $0.arguments = ["--lsp"]
      $0.argumentsRequireProgram = ["tsc", "rubocop"]
    },
    rule(.testRunner) {
      $0.programs = ["vitest", "jest", "mocha", "pytest", "xctest", "playwright", "rspec"]
      // What they run the tests in comes with the same package, or says so in its title.
      $0.jobs = [
        "vitest": [], "jest": [], "mocha": [], "rspec": [], "playwright": [],
        "@playwright/test": [],
      ]
      $0.hosted = ["org.apache.maven.surefire.booter.ForkedBooter", "surefirebooter"]
    },
    watching,
    // It ends by itself. What builds again and again is one of those above.
    rule(.other) { $0.jobs = ["vite": ["build"]] },
    rule(.devServer) {
      // `dev` and `serve` are scripts of that name, as in `pnpm dev` or `node scripts/dev.mjs`.
      $0.programs = [
        "dev", "serve", "vite", "nodemon", "webpack-dev-server", "http-server", "live-server",
        "browser-sync", "uvicorn", "gunicorn", "puma", "metro",
        // These serve nothing. They wait for files to change and tell or run something then.
        "fswatch", "watchexec", "entr", "chokidar", "chokidar-cli",
      ]
      $0.executables = ["air"]
      // They write a title over their command line.
      $0.jobs = ["next-server": [], "puma": [], "gunicorn": [], "sidekiq": []]
    },
    rule(.devServer) {
      $0.arguments = ["dev", "serve", "preview"]
      $0.argumentsRequireProgram = [
        "next", "nuxt", "nuxi", "astro", "storybook", "wrangler", "turbo", "nx", "remix", "expo",
        "docusaurus",
      ]
    },
    rule(.devServer) { $0.jobs = serverCommands },
    // Every project of Django has this script of its own.
    rule(.devServer) {
      $0.arguments = ["runserver"]
      $0.argumentsRequireProgram = ["manage"]
    },
    rule(.devServer) {
      $0.arguments = ["-S"]
      $0.argumentsRequireProgram = ["php"]
    },
    rule(.devServer) {
      $0.arguments = ["phx.server"]
      $0.argumentsRequireProgram = ["beam.smp"]
    },
    // After the rule above, because the same program also compiles, and then it can watch.
    rule(.languageServer) { $0.programs = ["tsgo"] },
  ])

  /// Programs that do other things as well, and what each of them is told when it has to serve
  /// something and wait.
  private static let serverCommands: [String: Set<String>] = [
    "next": ["start"], "remix": ["vite:dev"], "react-router": ["dev"], "@react-router/dev": ["dev"],
    "docusaurus": ["start"], "gatsby": ["develop", "serve"], "vercel": ["dev"], "netlify": ["dev"],
    "webpack": ["serve", "server", "s"], "webpack-cli": ["serve", "server", "s"],
    "rspack": ["serve", "server", "s", "dev", "preview"],
    "@rspack/cli": ["serve", "server", "s", "dev", "preview"],
    "rsbuild": ["dev", "preview"], "@rsbuild/core": ["dev", "preview"],
    "ng": ["serve", "s", "dev"], "@angular/cli": ["serve", "s", "dev"],
    "vue-cli-service": ["serve"], "@vue/cli-service": ["serve"],
    // It starts the second one, which is told nothing any more.
    "react-scripts": ["start"], "react-scripts/start": [],
    "expo": ["start", "run:ios", "run:android"], "react-native": ["start"],
    "flask": ["run"], "fastapi": ["dev", "run"], "streamlit": ["run"], "mkdocs": ["serve"],
    "http.server": [], "celery": ["worker", "beat"],
    "rails": ["server", "s"], "jekyll": ["serve", "server", "s"], "hugo": ["server", "serve"],
    // Every project of Laravel has this script of its own.
    "artisan": ["serve"],
  ]

  static let simulator = rule(.simulator) {
    $0.pathContains = ["/CoreSimulator/"]
    $0.programs = ["launchd_sim"]
  }

  static let mcpServer = rule(.mcpServer) {
    $0.words = ["mcp"]
    $0.textContains = ["modelcontextprotocol"]
  }

  /// Anything that was asked to wait for files to change.
  private static let watching = rule(.devServer) {
    $0.checksNodeWatch = true
    $0.arguments = ["--watch", "-w", "watch", "--reload"]
    $0.argumentPrefixes = ["--watch="]
  }

  /// The same for a container command, where `-w` is the folder to run something in.
  private static let watchingForContainers = rule(.devServer) {
    $0.arguments = ["--watch", "watch"]
  }

  /// What sounds like a database although no rule knows it. Anybody can write a server that keeps
  /// everything in memory, so no list of programs is ever complete.
  private static let soundingLikeDatabase = rule(.database) {
    $0.textContains = [
      "sql", "pglite", "redis", "mongo", "postgres", "mariadb", "memcache", "rabbit", "kafka",
      "dynamo", "firestore", "database", "emulator", "arango", "cassandra", "clickhouse",
      "cockroach", "couchbase", "elastic", "hazelcast", "memgraph", "milvus", "neo4j",
      "opensearch", "scylla", "tarantool", "tigerbeetle", "zookeeper",
    ]
    $0.wordEndings = ["db", "kv", "mq"]
    $0.words = ["queue", "broker", "cache", "store", "storage"]
  }

  /// Tools that are called after what they work with, and keep nothing: `postgres-mcp`. Debuggers
  /// only end in the same letters.
  private static let calledAfterDatabase = rule(.other) {
    $0.textContains = ["modelcontextprotocol", "language-server", "langserver"]
    $0.words = ["mcp", "lsp", "adb", "gdb", "ipdb", "lldb", "pdb"]
  }

  /// Whether something of a kind may be a database, by the names of its program, its script and
  /// its package. A name proves nothing, so the kind stays what it is.
  static func soundsLikeDatabase(_ kind: ProcessKind, called names: [String]) -> Bool {
    // The folder of a Project can make an MCP server of what lies in it.
    [.other, .devServer, .mcpServer].contains(kind)
      && names.contains { CommandShape.isCalled($0, like: soundingLikeDatabase) }
      && !names.contains { CommandShape.isCalled($0, like: calledAfterDatabase) }
  }

  /// Whether a process of the kind `virtualMachine` only starts a machine, keeps it alive or
  /// connects it, and is none itself.
  static func keepsMachine(_ process: ProcessRecord) -> Bool {
    VirtualMachineProgram(process)?.role == .keeper
  }

  /// Whether a container command was asked to wait for files to change.
  static func isWatchingForContainers(_ process: ProcessRecord) -> Bool {
    CommandShape(process).matches(watchingForContainers)
  }

  private static func rule(_ kind: ProcessKind, _ configure: (inout Rule) -> Void) -> Rule {
    var rule = Rule(kind)
    configure(&rule)
    return rule
  }
}
