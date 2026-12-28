/// What keeps data or messages for other programs, besides the databases nearly everybody knows.
///
/// What each process is called comes from the scripts that start it, and the sentences from the
/// documentation.
extension ProgramCatalog {
  static let dataServers: [Entry] = databasesAndBrokers + emulators

  /// What stands in for a database somewhere else while a program is written. Most of them have
  /// everything only in memory.
  private static let emulators: [Entry] = [
    dataServer(
      "DynamoDB Local", files: ["DynamoDBLocal"], isScript: true,
      "A database on this Mac that stands in for DynamoDB of AWS.",
      lost: "What is stored in it is gone, unless it keeps that in a file."),
    dataServer(
      "Firestore emulator", files: ["cloud-firestore-emulator"], isScript: true,
      "A database on this Mac that stands in for Firestore of Google.",
      lost: "Everything that is stored in it is gone."),
    dataServer(
      "Realtime Database emulator", files: ["firebase-database-emulator"], isScript: true,
      "A database on this Mac that stands in for the one of Firebase.",
      lost: "Everything that is stored in it is gone."),
    Entry(
      "Firebase emulators", files: ["firebase", "firebase-tools"],
      commands: ["emulators:start", "emulators:exec"], isScript: true,
      "Stand in for the services of Firebase on this Mac.",
      busyWhen: "a program asks them a lot",
      lost: "Everything that is stored in them is gone, unless they were told to save it."),
  ]

  private static let databasesAndBrokers: [Entry] = [
    dataServer(
      "Memcached", files: ["memcached"],
      "Keeps data of other programs in memory for quick access.",
      lost: "Everything it keeps is gone until the programs put it there again."),
    dataServer(
      "etcd", files: ["etcd"],
      "Keeps settings that several programs share, often those of Kubernetes."),
    dataServer(
      "ClickHouse", files: ["clickhouse", "clickhouse-server", "clickhouse-keeper"],
      "A database for questions about very large amounts of data."),
    dataServer(
      "CockroachDB", files: ["cockroach"], "A database that keeps the data of other programs."),
    dataServer(
      "InfluxDB", files: ["influxd", "influxdb3"],
      "A database for values that are measured again and again."),
    dataServer(
      "Neo4j", files: ["org.neo4j", "com.neo4j"], isScript: true,
      "A database for things and how they are connected."),
    dataServer(
      "Cassandra", files: ["CassandraDaemon"], isScript: true,
      "A database that keeps the data of other programs."),
    dataServer(
      "OpenSearch", files: ["org.opensearch"], isScript: true,
      "Searches in large amounts of text and data for other programs."),
    dataServer(
      "Meilisearch", files: ["meilisearch"], "Searches in text and data for other programs."),
    dataServer(
      "Typesense", files: ["typesense-server"], "Searches in text and data for other programs."),
    dataServer("Qdrant", files: ["qdrant"], similar),
    dataServer("Weaviate", files: ["weaviate"], similar),
    broker("NATS", files: ["nats-server"], "Passes messages between programs."),
    broker(
      "RabbitMQ", files: ["beam.smp"], commands: ["rabbit"],
      "Passes messages between programs, and keeps them until somebody takes them."),
    broker("Mosquitto", files: ["mosquitto"], "Passes messages between devices and programs."),
    dataServer(
      "Kafka", files: ["kafka.Kafka"], isScript: true,
      "Passes messages between programs, and keeps them for later."),
    dataServer(
      "ZooKeeper", files: ["QuorumPeerMain"], isScript: true,
      "Keeps settings that several programs share, often those of Kafka."),
  ]

  private static let similar =
    "A database that finds what is similar, mostly for programs that work with AI."

  private static func dataServer(
    _ name: String, files: [String], isScript: Bool = false, _ summary: String,
    lost: String = "Requests in progress fail, and programs that use it lose their connection."
  ) -> Entry {
    Entry(
      name, files: files, isScript: isScript, summary, busyWhen: "a program asks it a lot",
      lost: lost)
  }

  private static func broker(
    _ name: String, files: [String], commands: Set<String> = [], _ summary: String
  ) -> Entry {
    Entry(
      name, files: files, commands: commands, summary, busyWhen: "programs send a lot",
      lost: "Messages it has not passed on yet may be lost.")
  }
}
