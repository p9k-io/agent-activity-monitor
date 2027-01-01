import AAMCore
import Testing

/// Databases, and whatever else keeps data or messages that other programs come back for.
struct DataServerTests {
  let catalog = ProgramCatalog.standard

  @Test(arguments: [
    ("/opt/bin/minio", ["minio", "server", "/work/files"], "MinIO"),
    ("/opt/bin/memcached", ["memcached", "-l", "localhost"], "Memcached"),
    ("/opt/bin/etcd", ["etcd"], "etcd"),
    ("/opt/bin/clickhouse", ["clickhouse", "server"], "ClickHouse"),
    ("/opt/bin/clickhouse", ["clickhouse", "--server", "--", "--tcp_port=9000"], "ClickHouse"),
    // Its installer gives it a name for each of its jobs.
    ("/opt/bin/clickhouse", ["clickhouse-server", "-C", "/work/config.xml"], "ClickHouse"),
    ("/opt/bin/clickhouse", ["clickhouse", "keeper"], "ClickHouse"),
    ("/opt/bin/cockroach", ["cockroach", "start-single-node", "--insecure"], "CockroachDB"),
    ("/opt/bin/cockroach", ["cockroach", "start", "--join=localhost"], "CockroachDB"),
    ("/opt/bin/cockroach", ["cockroach", "demo"], "CockroachDB"),
    ("/opt/bin/influxd", ["influxd"], "InfluxDB"),
    ("/opt/bin/influxdb3", ["influxdb3", "serve", "--node-id", "example"], "InfluxDB"),
    ("/opt/bin/meilisearch", ["meilisearch", "--db-path", "/work/data.ms"], "Meilisearch"),
    ("/opt/bin/typesense-server", ["typesense-server", "--data-dir=/work"], "Typesense"),
    ("/opt/bin/qdrant", ["qdrant"], "Qdrant"),
    ("/opt/bin/weaviate", ["weaviate", "--port", "8080"], "Weaviate"),
    ("/opt/bin/nats-server", ["nats-server", "-js"], "NATS"),
    ("/opt/sbin/mosquitto", ["mosquitto", "-c", "/work/mosquitto.conf"], "Mosquitto"),
    // Erlang runs it, and has its own arguments before that.
    (
      "/opt/erlang/erts-17.0/bin/beam.smp",
      [
        "/opt/erlang/erts-17.0/bin/beam.smp", "-W", "w", "-MBas", "ageffcbf", "--", "-root",
        "/opt/erlang", "-progname", "erl", "--", "-home", "/work", "--", "-pa", "", "-noshell",
        "-noinput", "-s", "rabbit", "boot", "-boot", "start_sasl",
      ], "RabbitMQ"
    ),
    // Java runs these.
    (
      "/opt/jdk/bin/java",
      ["java", "-Xmx1g", "-cp", "/opt/kafka/libs/*", "kafka.Kafka", "/work/server.properties"],
      "Kafka"
    ),
    (
      "/opt/jdk/bin/java",
      [
        "java", "-Dzookeeper.log.dir=/work", "-cp", "/opt/zookeeper/lib/*",
        "org.apache.zookeeper.server.quorum.QuorumPeerMain", "/work/zoo.cfg",
      ], "ZooKeeper"
    ),
    (
      "/opt/jdk/bin/java",
      [
        "java", "-ea", "-Dcassandra.storagedir=/work", "-cp", "/opt/cassandra/lib/*",
        "org.apache.cassandra.service.CassandraDaemon",
      ], "Cassandra"
    ),
    (
      "/opt/jdk/bin/java",
      ["java", "-Xshare:auto", "-cp", "/opt/lib/*", "org.opensearch.bootstrap.OpenSearch"],
      "OpenSearch"
    ),
    (
      "/opt/jdk/bin/java",
      ["java", "-cp", "/opt/neo4j/lib/*", "org.neo4j.server.CommunityEntryPoint"], "Neo4j"
    ),
    (
      "/opt/jdk/bin/java",
      ["java", "-cp", "/opt/lib/*", "com.neo4j.server.enterprise.EnterpriseEntryPoint"], "Neo4j"
    ),
    // What starts it, and waits for it to end.
    (
      "/opt/jdk/bin/java",
      ["java", "-cp", "/opt/lib/*", "org.neo4j.server.startup.Neo4jCommand", "console"], "Neo4j"
    ),
    // What stands in for a database somewhere else, and often has everything only in memory.
    (
      "/opt/jdk/bin/java",
      [
        "java", "-Djava.library.path=./DynamoDBLocal_lib", "-jar", "DynamoDBLocal.jar",
        "-inMemory",
      ], "DynamoDB Local"
    ),
    (
      "/opt/jdk/bin/java",
      [
        "java", "-XX:+IgnoreUnrecognizedVMOptions", "-XX:UseAVX=2", "-Duser.language=en", "-jar",
        "/work/.cache/firebase/emulators/cloud-firestore-emulator-v1.20.2.jar", "--port", "8080",
      ], "Firestore emulator"
    ),
    (
      "/opt/jdk/bin/java",
      [
        "java", "-Duser.language=en", "-jar",
        "/work/.cache/firebase/emulators/firebase-database-emulator-v4.11.2.jar", "--port", "9000",
      ], "Realtime Database emulator"
    ),
    // Those for users and files run in here, and it starts the others.
    (
      "/opt/bin/node", ["node", "/opt/bin/firebase", "emulators:start", "--only", "auth"],
      "Firebase emulators"
    ),
    ("/opt/bin/firebase", ["firebase", "emulators:exec", "npm test"], "Firebase emulators"),
  ])
  func `what keeps data or messages for other programs is one kind`(
    path: String, arguments: [String], name: String
  ) {
    let process = ProcessRecord.make(1, path: path, arguments: arguments)

    #expect(ProcessClassifier.standard.kind(of: process) == .database)
    #expect(catalog.program(of: process).name == name)
    #expect(catalog.note(on: process) != nil)
  }

  /// A test that brings its own keeps it in a file with the version in its name.
  @Test(arguments: [
    "/work/.cache/weaviate-embedded/weaviate-v1.30.5-0123456789abcdef",
    "/work/.cache/mongodb-binaries/mongod-arm64-darwin-7.0.14",
  ])
  func `one that a program has fetched for itself is a database as well`(path: String) {
    let process = ProcessRecord.make(1, path: path, arguments: [path, "--port", "8080"])

    #expect(ProcessClassifier.standard.kind(of: process) == .database)
  }

  @Test(arguments: [
    // The same program asks one that runs somewhere else.
    ("/opt/bin/clickhouse", ["clickhouse", "client", "--host", "db.example"]),
    ("/opt/bin/clickhouse", ["clickhouse", "local", "--query", "SELECT 1"]),
    ("/opt/bin/cockroach", ["cockroach", "sql", "--url", "example"]),
    ("/opt/bin/mosquitto_sub", ["mosquitto_sub", "-t", "example"]),
    ("/opt/bin/etcdctl", ["etcdctl", "watch-prefix", "example"]),
    ("/opt/bin/mc", ["mc", "ls"]),
    // Others that Erlang and Java run.
    ("/opt/erlang/erts-17.0/bin/beam.smp", ["beam.smp", "--", "-s", "storefront", "start"]),
    (
      "/opt/erlang/erts-17.0/bin/beam.smp",
      ["beam.smp", "--", "-escript", "main", "rabbitmqctl_escript"]
    ),
    ("/opt/jdk/bin/java", ["java", "-cp", "lib/*", "org.apache.cassandra.tools.NodeTool"]),
    ("/opt/jdk/bin/java", ["java", "-cp", "lib/*", "org.apache.catalina.startup.Bootstrap"]),
    ("/opt/bin/node", ["node", "tools/qdrant.js"]),
    ("/opt/bin/node", ["node", "/opt/bin/firebase", "deploy"]),
    ("/opt/jdk/bin/java", ["java", "-jar", "/work/lib/storefront-v1.2.0.jar"]),
  ])
  func `what only talks to one is none`(path: String, arguments: [String]) {
    #expect(
      ProcessClassifier.standard.kind(of: .make(1, path: path, arguments: arguments)) != .database)
  }

  // MARK: On this Mac while a program is written

  /// Each of them as its own documentation starts it, and as a package manager does.
  static let local: [(path: String, arguments: [String], name: String)] = [
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/pglite-server"], "PGlite"),
    (
      "/opt/bin/node",
      ["node", "/work/node_modules/@electric-sql/pglite-socket/dist/scripts/server.js"],
      "PGlite"
    ),
    ("/opt/bin/node", ["npm exec pglite-server --port=5433"], "PGlite"),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/prisma", "dev"], "Prisma Postgres"),
    // pnpm runs the file itself, and that is called like many others.
    (
      "/opt/bin/node", ["node", "/work/node_modules/prisma/build/index.js", "dev"],
      "Prisma Postgres"
    ),
    ("/opt/bin/node", ["npm exec prisma dev --name storefront"], "Prisma Postgres"),
    // What it leaves in the background.
    (
      "/opt/bin/node", ["node", "/work/node_modules/@prisma/dev/dist/daemon.cjs", "default"],
      "Prisma Postgres"
    ),
    (
      "/opt/bin/node",
      [
        "node", "/work/node_modules/@prisma/composer-prisma-cloud/dist/postgres-main.mjs", "--port",
        "5000",
      ],
      "Prisma Postgres"
    ),
    ("/opt/bin/surreal", ["surreal", "start", "memory"], "SurrealDB"),
    ("/opt/bin/surreal", ["surreal", "start", "--user", "root", "surrealkv:db"], "SurrealDB"),
    // As version 4 has it.
    ("/opt/bin/surreal", ["surreal", "db", "start", "--bind", "localhost:8000"], "SurrealDB"),
    ("/opt/bin/sqld", ["sqld", "--http-listen-addr", "localhost:8081"], "libSQL"),
    ("/opt/bin/turso", ["turso", "dev", "--port", "8080"], "Turso"),
    ("/opt/bin/dolt", ["dolt", "sql-server", "--port", "3307"], "Dolt"),
    ("/opt/bin/dolt", ["dolt", "--data-dir", "/work/data", "sql-server"], "Dolt"),
    ("/opt/bin/pocketbase", ["pocketbase", "serve"], "PocketBase"),
    ("/opt/bin/pocketbase", ["pocketbase", "--dir=/work/data", "serve"], "PocketBase"),
    ("/opt/bin/chroma", ["chroma", "run", "--path", "db"], "Chroma"),
    ("/opt/bin/python3.14", ["/opt/bin/python3.14", "/opt/bin/chroma", "run"], "Chroma"),
    ("/opt/bin/node", ["node", "/work/node_modules/chromadb/dist/cli.mjs", "run"], "Chroma"),
    ("/opt/bin/convex-local-backend", ["convex-local-backend", "--port", "3210"], "Convex"),
    ("/opt/bin/rqlited", ["rqlited", "/work/data"], "rqlite"),
    ("/opt/bin/keydb-server", ["keydb-server", "--port", "6380"], "KeyDB"),
    ("/opt/bin/spacetimedb-standalone", ["spacetimedb-standalone", "start"], "SpacetimeDB"),
    ("/opt/bin/weed", ["weed", "server", "-dir=/work/data", "-s3"], "SeaweedFS"),
    ("/opt/bin/weed", ["weed", "mini"], "SeaweedFS"),
    ("/opt/bin/rustfs", ["rustfs", "/work/data"], "RustFS"),
    ("/opt/bin/garage", ["garage", "-c", "/work/garage.toml", "server"], "Garage"),
    ("/opt/bin/vault", ["vault", "server", "-dev"], "Vault"),
    ("/opt/bin/bao", ["bao", "server", "-dev"], "OpenBao"),
    ("/opt/bin/consul", ["consul", "agent", "-dev"], "Consul"),
    // Messages, and work that waits for somebody to do it.
    ("/opt/bin/temporal", ["temporal", "server", "start-dev"], "Temporal"),
    ("/opt/bin/inngest", ["inngest", "dev", "-u", "http://localhost:3000"], "Inngest"),
    ("/opt/bin/node", ["npm exec inngest-cli@latest dev"], "Inngest"),
    ("/opt/bin/restate-server", ["restate-server"], "Restate"),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/restate-server"], "Restate"),
    (
      "/opt/bin/node", ["node", "/work/node_modules/@restatedev/restate-server/lib/index.js"],
      "Restate"
    ),
    ("/opt/bin/nsqd", ["nsqd", "--lookupd-tcp-address=localhost:4160"], "NSQ"),
    ("/opt/bin/beanstalkd", ["beanstalkd", "-l", "localhost"], "beanstalkd"),
    ("/opt/bin/lavinmq", ["lavinmq", "-c", "/work/lavinmq.ini"], "LavinMQ"),
    (
      "/opt/jdk/bin/java",
      ["java", "-Dactivemq.home=/opt/activemq", "-jar", "/opt/activemq/bin/activemq.jar", "start"],
      "ActiveMQ"
    ),
    (
      "/opt/jdk/bin/java",
      ["java", "-cp", "lib/*", "org.apache.activemq.artemis.boot.Artemis", "run"], "ActiveMQ"
    ),
    (
      "/opt/jdk/bin/java",
      ["java", "-cp", "lib/*", "org.apache.pulsar.PulsarStandaloneStarter", "--no-functions"],
      "Pulsar"
    ),
    // What stands in for a service somewhere else.
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/azurite", "--silent"], "Azurite"),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/azurite-queue"], "Azurite"),
    ("/opt/bin/node", ["node", "/work/node_modules/azurite/dist/src/blob/main.js"], "Azurite"),
    ("/opt/bin/python3", ["python3", "/work/.venv/bin/moto_server", "-p3000"], "Moto"),
    ("/opt/bin/python3", ["python3", "/opt/bin/localstack", "start"], "LocalStack"),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/dynalite", "--port", "4567"], "dynalite"),
    (
      "/opt/bin/node", ["node", "/work/node_modules/dynalite/cli.js", "--port", "4567"], "dynalite"
    ),
    ("/opt/bin/node", ["node", "/work/node_modules/kinesalite/cli.js"], "kinesalite"),
    ("/opt/jdk/bin/java", ["java", "-jar", "/work/elasticmq-server-1.7.1.jar"], "ElasticMQ"),
    ("/opt/bin/fake-gcs-server", ["fake-gcs-server", "-backend", "memory"], "fake-gcs-server"),
  ]

  @Test(arguments: local)
  func `what a program brings to be written against is a database as well`(
    path: String, arguments: [String], name: String
  ) {
    let process = ProcessRecord.make(1, path: path, arguments: arguments, cwd: "/work/storefront")

    #expect(ProcessClassifier.standard.kind(of: process) == .database)
    #expect(catalog.program(of: process).name == name)
    #expect(catalog.note(on: process) != nil)
  }

  /// Each of these programs does more than that, and most of it is over in a moment.
  static let otherJobs: [(path: String, arguments: [String])] = [
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/prisma", "generate"]),
    ("/opt/bin/node", ["node", "/work/node_modules/prisma/build/index.js", "studio"]),
    // The word is there, and it is not what the program was asked for.
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/prisma", "migrate", "dev"]),
    ("/opt/bin/node", ["npm exec prisma migrate dev"]),
    ("/opt/bin/surreal", ["surreal", "sql", "--endpoint", "http://localhost:8000"]),
    ("/opt/bin/surreal", ["surreal", "db", "sql"]),
    ("/opt/bin/surreal", ["surreal", "export", "start"]),
    ("/opt/bin/turso", ["turso", "db", "shell", "dev"]),
    ("/opt/bin/dolt", ["dolt", "diff"]),
    ("/opt/bin/pocketbase", ["pocketbase", "migrate", "up"]),
    ("/opt/bin/chroma", ["chroma", "browse", "run"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/convex", "dev"]),
    ("/opt/bin/weed", ["weed", "shell"]),
    ("/opt/bin/garage", ["garage", "status"]),
    ("/opt/bin/vault", ["vault", "kv", "get", "server"]),
    ("/opt/bin/bao", ["bao", "status"]),
    ("/opt/bin/consul", ["consul", "kv", "get", "agent"]),
    ("/opt/bin/temporal", ["temporal", "workflow", "list"]),
    ("/opt/bin/python3", ["python3", "/opt/bin/localstack", "logs", "start"]),
    ("/opt/jdk/bin/java", ["java", "-jar", "/opt/activemq/bin/activemq.jar", "stop"]),
    // Whatever a person has called like that.
    ("/opt/bin/node", ["node", "prisma/seed.ts", "dev"]),
  ]

  @Test(arguments: otherJobs)
  func `the same program is none while it does something else`(path: String, arguments: [String]) {
    let process = ProcessRecord.make(1, path: path, arguments: arguments, cwd: "/work/storefront")

    #expect(ProcessClassifier.standard.kind(of: process) != .database)
  }
}
