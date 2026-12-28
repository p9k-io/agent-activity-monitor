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
  @Test func `one that a program has fetched for itself is a database as well`() {
    let process = ProcessRecord.make(
      1, path: "/work/.cache/weaviate-embedded/weaviate-v1.30.5-0123456789abcdef",
      arguments: ["/work/.cache/weaviate-embedded/weaviate-v1.30.5-0123456789abcdef", "--host"])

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
}
