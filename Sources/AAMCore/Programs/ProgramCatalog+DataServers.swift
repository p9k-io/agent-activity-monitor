/// What keeps data or messages for other programs, besides the databases nearly everybody knows.
///
/// What each process is called comes from the scripts that start it, and the sentences from the
/// documentation.
extension ProgramCatalog {
  static let dataServers: [Entry] =
    databasesAndBrokers + localDatabases + stores + workKeepers + emulators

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
    dataServer(
      "Azurite", files: ["azurite", "azurite-blob", "azurite-queue", "azurite-table"],
      isScript: true, "Stands in for the storage of Microsoft Azure on this Mac.",
      lost: "What it keeps only in memory is gone."),
    dataServer(
      "Moto", files: ["moto_server"], isScript: true,
      "Stands in for the services of AWS on this Mac.",
      lost: "Everything that is stored in it is gone."),
    dataServer(
      "LocalStack", files: ["localstack"], commands: ["start"], isScript: true,
      "Runs a container that stands in for the services of AWS.",
      lost: "What is stored in there may be gone."),
    dataServer(
      "dynalite", files: ["dynalite"], isScript: true,
      "A database on this Mac that stands in for DynamoDB of AWS.", lost: unlessInFolder),
    dataServer(
      "kinesalite", files: ["kinesalite"], isScript: true,
      "Passes data on as it comes in, and stands in for Kinesis of AWS.", lost: unlessInFolder),
    dataServer(
      "ElasticMQ", files: ["elasticmq-server"], isScript: true,
      "Passes messages between programs, and stands in for SQS of AWS.",
      lost: "The messages in it are gone, unless it was told to save them."),
    dataServer(
      "fake-gcs-server", files: ["fake-gcs-server"],
      "Stands in for the file storage of Google Cloud on this Mac.",
      lost: "What it keeps only in memory is gone."),
  ]

  private static let unlessInFolder =
    "What is stored in it is gone, unless it was told to keep that in a folder."

  /// What a program is often written against, before it gets a database that lasts.
  private static let localDatabases: [Entry] = [
    dataServer(
      "PGlite", files: ["pglite-server", "@electric-sql/pglite-socket"], isScript: true,
      "A small PostgreSQL that runs in JavaScript, mostly for development.",
      lost: unlessInFolder),
    dataServer(
      "Prisma Postgres", files: ["prisma"], commands: ["dev"], isScript: true,
      "A PostgreSQL database on this Mac for writing programs with Prisma."),
    dataServer(
      "Prisma Postgres", part: "server",
      files: ["@prisma/dev", "@prisma/composer-prisma-cloud/postgres-main"], isScript: true,
      "Keeps the databases that prisma dev has made, also after that has ended."),
    dataServer(
      "Prisma buckets", files: ["@prisma/composer-prisma-cloud/buckets-main"], isScript: true,
      "Stores files for programs that are written with Prisma, also after prisma dev has ended."),
    dataServer(
      "SurrealDB", files: ["surreal"], commands: ["start"],
      "A database for tables, documents and how things are connected.", lost: unlessInFolder),
    dataServer(
      "libSQL", files: ["sqld"], "Lets programs use an SQLite database over the network."),
    dataServer(
      "Turso", files: ["turso"], commands: ["dev"],
      "Runs a libSQL database on this Mac while a program is written.",
      lost: "Everything that is stored in it is gone, unless it was given a file."),
    dataServer(
      "Dolt", files: ["dolt"], commands: ["sql-server"],
      "A database whose data has versions, as code has them in Git."),
    dataServer(
      "PocketBase", files: ["pocketbase"], commands: ["serve"],
      "A database with accounts, files and a page to look after them, in one program."),
    dataServer(
      "Chroma", files: ["chroma", "chromadb"], commands: ["run"], isScript: true, similar),
    dataServer(
      "Convex", files: ["convex-local-backend"],
      "Runs the database and the functions of a Convex project on this Mac."),
    dataServer(
      "rqlite", files: ["rqlited"],
      "A database made of SQLite that several computers can keep together."),
    dataServer(
      "KeyDB", files: ["keydb-server"], "Keeps data of other programs in memory for quick access.",
      lost: "Its data is gone if saving to disk is switched off."),
    dataServer(
      "SpacetimeDB", files: ["spacetimedb-standalone"], commands: ["start"],
      "A database that runs a part of the application as well, mostly of games."),
  ]

  /// Files, passwords and settings.
  private static let stores: [Entry] = [
    fileStore(
      "SeaweedFS", files: ["weed"],
      commands: ["server", "mini", "master", "volume", "filer", "s3"]),
    fileStore("RustFS", files: ["rustfs"]),
    fileStore("Garage", files: ["garage"], commands: ["server"]),
    dataServer("Vault", files: ["vault"], commands: ["server"], secrets, lost: ofDevServer),
    dataServer("OpenBao", files: ["bao"], commands: ["server"], secrets, lost: ofDevServer),
    dataServer(
      "Consul", files: ["consul"], commands: ["agent"],
      "Tells programs where to find each other, and keeps settings they share.",
      lost: ofDevServer),
  ]

  private static let secrets = "Keeps passwords and keys for other programs."
  private static let ofDevServer = "Everything in it is gone if it was started with -dev."

  /// What keeps work until it is done.
  private static let workKeepers: [Entry] = [
    dataServer(
      "Temporal", files: ["temporal"], commands: ["server"],
      "Keeps track of work in many steps, and hands each step to a program.",
      lost: "All of that is gone, unless it was told to keep it in a file."),
    dataServer(
      "Inngest", files: ["inngest", "inngest-cli"], commands: ["dev", "start"], isScript: true,
      "Runs the background work of a program step by step.",
      lost: "What still waits to be done is gone, unless it was told to save that."),
    dataServer(
      "Restate", files: ["restate-server", "@restatedev/restate-server"], isScript: true,
      "Runs work in many steps, and goes on after a crash where that stopped.",
      lost: "Work in progress stops until it runs again."),
    broker("NSQ", files: ["nsqd"], "Passes messages between programs."),
    dataServer(
      "beanstalkd", files: ["beanstalkd"],
      "Keeps a queue of work for programs that take one piece after the other.",
      lost: unlessInFolder),
    broker(
      "LavinMQ", files: ["lavinmq"],
      "Passes messages between programs, and keeps them until somebody takes them."),
    broker(
      "ActiveMQ", files: ["activemq", "Artemis"], commands: ["start", "run"], isScript: true,
      "Passes messages between programs, and keeps them until somebody takes them."),
    broker(
      "Pulsar", files: ["PulsarStandaloneStarter", "PulsarBrokerStarter"], isScript: true,
      "Passes messages between programs, and keeps them for later."),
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
    _ name: String, part: String? = nil, files: [String], commands: Set<String> = [],
    isScript: Bool = false, _ summary: String,
    lost: String = "Requests in progress fail, and programs that use it lose their connection."
  ) -> Entry {
    Entry(
      name, part: part, files: files, commands: commands, isScript: isScript, summary,
      busyWhen: "a program asks it a lot", lost: lost)
  }

  private static func fileStore(
    _ name: String, files: [String], commands: Set<String> = []
  ) -> Entry {
    Entry(
      name, files: files, commands: commands,
      "Stores files for other programs in the way Amazon S3 does.",
      busyWhen: "a program stores or reads many files", lost: "Transfers in progress fail.")
  }

  private static func broker(
    _ name: String, files: [String], commands: Set<String> = [], isScript: Bool = false,
    _ summary: String
  ) -> Entry {
    Entry(
      name, files: files, commands: commands, isScript: isScript, summary,
      busyWhen: "programs send a lot", lost: "Messages it has not passed on yet may be lost.")
  }
}
