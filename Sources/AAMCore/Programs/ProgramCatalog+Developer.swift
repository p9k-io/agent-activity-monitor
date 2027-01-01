/// What the helpers of developers are for, by the names of their files, packages and classes.
///
/// The sentences come from the documentation or the help of each program. A command that ends a
/// program is only there when it does not matter where or how the program was started.
extension ProgramCatalog {
  static let developerPrograms: [Entry] = [
    agents, interpreters, packageManagers, containers, databases, buildServers, builds, compilers,
    models, languageServers, checks, webServers, managers, tests, simulators, tools, dataServers,
    keepers,
  ].flatMap { $0 }

  /// The commands whose `part` tells what they do with images and containers.
  static let containerPrograms = [
    "docker", "docker-compose", "docker-buildx", "podman", "nerdctl", "container",
  ]

  // MARK: What is known by its kind

  static let mcpServerName = "MCP server"
  static let mcpServer = ProgramNote(
    "Gives an AI agent a tool, such as a browser or a database.",
    lost: "Its Session loses that tool.", startsAgain: "the next Session starts it again",
    comesBack: .withNextUse)
  static let simulated = ProgramNote(
    "Runs inside a simulator of an iPhone, an iPad or another device by Apple.",
    lost: "The simulator may stop working until it is started again.")

  // MARK: Agents

  private static let agents: [Entry] = [
    agent("Claude Code", files: ["claude", "@anthropic-ai/claude-code"]),
    agent("Codex", files: ["codex", "@openai/codex"]),
    agent("OpenCode", files: openCode),
    Entry(
      "OpenCode", part: "server", files: openCode, commands: ["serve"], isScript: true,
      "Does the work of one or more OpenCode windows.",
      busyWhen: "one of its Sessions works", lost: "What its Sessions are doing breaks off.",
      startsAgain: "the next OpenCode window starts it again", comesBack: .withNextUse),
    Entry(
      "opencode-pty",
      """
      Runs the commands OpenCode agents start in the background. What a command used in its last \
      seconds is counted here.
      """, busyWhen: "such a command works", lost: "Those commands end."),
    Entry(
      "cmux command", files: ["cmux"],
      "Talks to the cmux application for a script or an agent.",
      lost: "Only that one command ends."),
    Entry(
      "Agent Activity Monitor", files: ["Agent Activity Monitor.app"],
      "This application. It watches what AI agents started on this Mac."),
    Entry(
      "Agent Activity Monitor", part: "command line tool", files: ["aam"],
      "Tells a terminal or an AI agent what runs on this Mac."),
  ]

  /// Its program by all its names, and its packages.
  private static let openCode = ProcessRecord.openCodeNames + ["opencode-ai", "@opencode/cli"]

  private static func agent(_ name: String, files: [String]) -> Entry {
    Entry(
      name, files: files, isScript: true, "An AI coding agent that works in a terminal.",
      busyWhen: "it shows an answer or runs a tool",
      lost: "The answer in progress is lost. The Session can be resumed.")
  }

  // MARK: Interpreters

  private static let interpreters: [Entry] = [
    interpreter("node", runs: "a program written in JavaScript"),
    interpreter("bun", runs: "a program written in JavaScript or TypeScript").calling(4),
    interpreter("Deno", files: ["deno"], runs: "a program written in JavaScript or TypeScript"),
    interpreter("tsx", runs: "a program written in TypeScript"),
    interpreter("ts-node", runs: "a program written in TypeScript"),
    interpreter("Python", files: ["python"], runs: "a program written in Python"),
    interpreter("ruby", runs: "a program written in Ruby"),
    interpreter("perl", runs: "a program written in Perl"),
    interpreter("PHP", files: ["php"], runs: "a program written in PHP"),
    interpreter("Java", files: ["java"], runs: "a program written in Java or Kotlin"),
    interpreter(".NET", files: ["dotnet"], runs: "a program written for .NET"),
    interpreter("Lua", files: ["lua"], runs: "a program written in Lua"),
    interpreter("LuaJIT", files: ["luajit"], runs: "a program written in Lua"),
    interpreter("R", runs: "a program written in R"),
    interpreter("Rscript", runs: "a program written in R"),
    interpreter("Julia", files: ["julia"], runs: "a program written in Julia"),
    interpreter("Dart", files: ["dart"], runs: "a program written in Dart"),
    interpreter("Elixir", files: ["elixir"], runs: "a program written in Elixir"),
    interpreter("IEx", files: ["iex"], runs: "what a person types into the shell of Elixir"),
    interpreter("osascript", runs: "a script that controls applications"),
    shell("zsh"), shell("bash"), shell("sh"), shell("fish"), shell("dash"), shell("ksh"),
    shell("PowerShell", files: ["pwsh"]),
  ]

  private static func interpreter(
    _ name: String, files: [String]? = nil, runs program: String
  ) -> Entry {
    Entry(name, files: files, isScript: true, "Runs \(program).")
  }

  private static func shell(_ name: String, files: [String]? = nil) -> Entry {
    Entry(
      name, files: files, isScript: true, "Runs the commands of a terminal tab or of a script.",
      lost: "What runs in it usually ends too.")
  }

  // MARK: Package managers

  private static let packageManagers: [Entry] = [
    packageManager("npm"), packageManager("pnpm"), packageManager("yarn"),
    packageRunner("npx"), packageRunner("pnpx"), packageRunner("bunx"),
    Entry(
      "uv", isScript: true, "Installs packages for Python and runs programs that need them.",
      busyWhen: "it installs packages", lost: "What it runs ends too."),
    packageRunner("uvx"),
    Entry(
      "pip", isScript: true, "Installs packages for Python.", busyWhen: "it installs packages",
      lost: "The installation breaks off."),
    Entry(
      "Homebrew", files: ["brew"], isScript: true,
      "Installs and updates programs, mostly tools for developers.",
      busyWhen: "it installs or updates something", lost: "The installation breaks off."),
  ]

  private static func packageManager(_ name: String) -> Entry {
    Entry(
      name, isScript: true, "Installs the packages of a project and runs its scripts.",
      busyWhen: "it installs packages", lost: "What it runs ends too.")
  }

  private static func packageRunner(_ name: String) -> Entry {
    Entry(
      name, isScript: true, "Runs a program from a package without installing it first.",
      busyWhen: "it downloads the package", lost: "What it runs ends too.")
  }

  // MARK: Containers and virtual computers

  private static let containers: [Entry] =
    containerPrograms.map {
      Entry(
        $0, "Builds images and starts or controls containers.",
        lost: "A container it is attached to stops as well.")
    } + [
      Entry(
        "act", "Runs the workflows of GitHub Actions on this Mac, in containers.",
        busyWhen: "a workflow runs", lost: "The workflow it runs breaks off."),
      Entry(
        "Docker Desktop", files: ["Docker.app", "com.docker.backend"],
        "Runs containers in a virtual computer on this Mac.",
        busyWhen: "containers work or an image is built",
        lost: "Running containers stop. What they keep in volumes stays.",
        stopCommand: "docker desktop stop"),
      Entry(
        "OrbStack", files: ["OrbStack.app", "OrbStack Helper"],
        "Runs containers and Linux computers on this Mac.",
        busyWhen: "containers work or an image is built", lost: "Running containers stop.",
        stopCommand: "orb stop"),
      Entry(
        "Colima", files: ["colima"], "Starts and stops a virtual computer that runs containers."),
      Entry(
        "Lima", files: ["limactl"], "Runs virtual computers with Linux, also those of Colima.",
        lost: "The virtual computer it looks after may stop, with all containers in it."),
      Entry(
        "Tart", files: ["tart"], "Builds and runs virtual computers with macOS or Linux.",
        busyWhen: "something in one works", lost: "The virtual computer that runs in it stops."),
      Entry(
        "Lume", files: ["lume"], "Creates and runs virtual computers with macOS or Linux.",
        busyWhen: "something in one works", lost: "The virtual computers that run in it stop."),
      Entry(
        "vfkit", "Runs a virtual computer, usually one for containers.",
        busyWhen: "something in it works", lost: "Everything that runs in it stops."),
      Entry(
        "krunkit", "Runs a virtual computer, usually one for containers.",
        busyWhen: "something in it works", lost: "Everything that runs in it stops."),
      Entry(
        "gvproxy", "Connects a virtual computer to the network, usually one for containers.",
        busyWhen: "a lot of data moves in or out", lost: "Containers lose their network."),
      Entry(
        "QEMU", files: ["qemu-system-aarch64", "qemu-system-x86_64", "qemu-system-arm"],
        "Runs a whole virtual computer, such as a Linux machine or an Android phone.",
        busyWhen: "something in it works", lost: "Everything that runs in it stops."),
    ]

  // MARK: Databases

  private static let databases: [Entry] = [
    Entry(
      "PostgreSQL", files: ["postgres"], "A database that keeps the data of other programs.",
      busyWhen: "a program asks it a lot",
      lost: "Changes in progress are undone, and programs that use it lose their connection."),
    Entry(
      "MySQL", files: ["mysqld"], "A database that keeps the data of other programs.",
      busyWhen: "a program asks it a lot",
      lost: "Changes in progress are undone, and programs that use it lose their connection."),
    Entry(
      "MariaDB", files: ["mariadbd"], "A database that keeps the data of other programs.",
      busyWhen: "a program asks it a lot",
      lost: "Changes in progress are undone, and programs that use it lose their connection."),
    Entry(
      "Redis", files: ["redis-server"], "Keeps data of other programs in memory for quick access.",
      busyWhen: "a program asks it a lot",
      lost: "Its data is gone if saving to disk is switched off."),
    Entry(
      "Valkey", files: ["valkey-server"],
      "Keeps data of other programs in memory for quick access.",
      busyWhen: "a program asks it a lot",
      lost: "Its data is gone if saving to disk is switched off."),
    Entry(
      "MongoDB", files: ["mongod"], "A database that keeps the data of other programs.",
      busyWhen: "a program asks it a lot", lost: "Changes in progress may be lost."),
    Entry(
      "MinIO", files: ["minio"], "Stores files for other programs in the way Amazon S3 does.",
      busyWhen: "a program stores or reads many files", lost: "Transfers in progress fail."),
    Entry(
      "Elasticsearch", files: ["org.elasticsearch"], isScript: true,
      "Searches in large amounts of text and data for other programs.",
      busyWhen: "a program adds data or searches", lost: "Requests in progress fail."),
  ]

  // MARK: Build servers

  private static let buildServers: [Entry] = [
    buildServer(
      "MSBuild node", files: ["MSBuild", "msbuild"], commands: ["/nodemode:", "-nodemode:"],
      "Builds .NET programs, and waits about 15 minutes for the next build to make it faster.",
      stopCommand: "dotnet build-server shutdown"),
    buildServer(
      "VBCSCompiler",
      "Compiles C# and Visual Basic, and waits about 10 minutes for the next build.",
      stopCommand: "dotnet build-server shutdown"),
    buildServer(
      "Gradle daemon", files: ["GradleDaemon"],
      "Builds Java, Kotlin and Android projects, and waits up to 3 hours for the next build.",
      stopCommand: "gradle --stop"),
    buildServer(
      "Maven daemon", files: [maven], commands: ["-Dmvnd."],
      "Builds Java projects, and waits up to 3 hours for the next build.",
      stopCommand: "mvnd --stop"),
    buildServer(
      "Kotlin daemon", files: ["KotlinCompileDaemon"],
      "Compiles Kotlin, and waits up to 2 hours for the next build to make it faster."),
    buildServer(
      "Bazel server", files: ["bazel()"],
      "Builds and tests a project, and waits up to 3 hours for the next command.",
      startsAgain: "the next bazel command starts it again"),
    Entry(
      "turbo daemon", files: ["turbo"], commands: ["daemon"], isScript: true,
      "Watches a project so that turbo and code editors know what changed.",
      busyWhen: "many files change", lost: "Nothing that lasts.",
      startsAgain: "an editor or the next turbo watch starts it again", comesBack: .withNextUse),
    Entry(
      "nx daemon", files: ["nx/daemon/server/start"], isScript: true,
      "Watches a project so that nx commands answer faster.", busyWhen: "many files change",
      lost: "The next nx command takes longer to start.",
      startsAgain: "the next nx command starts it again", comesBack: .withNextUse),
  ]

  /// It loses nothing but the time it saves.
  private static func buildServer(
    _ name: String, files: [String]? = nil, commands: Set<String> = [], _ summary: String,
    startsAgain: String = "the next build starts it again", stopCommand: String? = nil
  ) -> Entry {
    Entry(
      name, files: files, commands: commands, isScript: true, summary,
      busyWhen: "a build is running", lost: "The next build takes longer to start.",
      startsAgain: startsAgain, stopCommand: stopCommand, comesBack: .withNextUse)
  }

  // MARK: Builds

  /// What starts Maven, and its daemon as well.
  private static let maven = "org.codehaus.plexus.classworlds.launcher.Launcher"

  private static let builds: [Entry] = [
    build("MSBuild", files: ["MSBuild", "msbuild"], "Builds .NET programs."),
    build("Maven", files: [maven], "Builds and tests Java projects."),
    build("Kotlin compiler", files: [CommandShape.kotlinCompiler], "Compiles Kotlin for the JVM."),
    build("sbt", files: ["sbt", "sbt-launch"], "Builds and tests projects in Scala and Java."),
    build(
      "Flutter", files: ["flutter", "flutter_tools"],
      "Builds, runs and tests apps written with Flutter."),
    build(
      "Gradle", files: ["gradle", "org.gradle", "gradle-wrapper"],
      "Builds Java, Kotlin and Android projects."),
    build(
      "Gradle", part: "worker", files: ["GradleWorkerMain"],
      "Runs tests or another step of a build for Gradle."),
    build("Bazel", files: ["bazel"], "Builds and tests a project."),
    build("turbo", "Runs the scripts of a project that has many packages."),
    build("nx", "Runs the scripts of a project that has many packages."),
    build("cmake", "Prepares and runs the build of a C or C++ project."),
    build("ninja", "Runs the steps of a build in the right order."),
    build("esbuild", "Bundles JavaScript and TypeScript for the tool that started it."),
    build("tailwindcss", files: ["tailwindcss", "@tailwindcss/cli"], "Builds styles for the web."),
    build("tsc", "Checks and compiles TypeScript code."),
    Entry(
      "Xcode", files: ["Xcode.app"], "The editor and build tool for apps for Apple devices.",
      busyWhen: "it builds or indexes a project"),
    Entry(
      "Xcode", part: "build service", files: ["SWBBuildService", "XCBBuildService"],
      "Runs the steps of a build for Xcode.", busyWhen: "a build is running",
      lost: "The current build stops.",
      startsAgain: "Xcode usually starts it again for the next build", comesBack: .withNextUse),
  ]

  private static func build(
    _ name: String, part: String? = nil, files: [String]? = nil, isScript: Bool = true,
    _ summary: String
  ) -> Entry {
    Entry(
      name, part: part, files: files, isScript: isScript, summary,
      busyWhen: "a build is running", lost: "The build it works on stops.")
  }

  /// Never a script. A person's own script may well be called `go` or `make`.
  private static func compiler(
    _ name: String, files: [String]? = nil, _ summary: String
  ) -> Entry {
    build(name, files: files, isScript: false, summary)
  }

  private static let compilers: [Entry] = [
    compiler("cargo", "Builds, tests and runs programs written in Rust."),
    compiler("rustc", "Compiles code written in Rust."),
    compiler("go", "Builds, tests and runs programs written in Go."),
    compiler("make", "Runs the steps of a build in the right order."),
    compiler("clang", files: ["clang", "clang++"], "Compiles C, C++ and Objective-C code."),
    compiler("ld", "Joins the compiled parts of a program into one file."),
    compiler("swift-frontend", "Compiles Swift code. One build can start many of them."),
    compiler("swift-build", "Builds a Swift package."),
    compiler("swift-test", "Builds a Swift package and runs its tests."),
    compiler("xcodebuild", "Builds and tests Xcode projects from a command line."),
  ]

  // MARK: AI models

  private static let models: [Entry] = [
    Entry(
      "Ollama", files: ["ollama", "Ollama.app"],
      "Runs AI models on this Mac for the apps that ask it.", busyWhen: "a model answers",
      lost: "An answer in progress stops."),
    Entry(
      "llama-server", "Runs one AI model on this Mac, often for Ollama.",
      busyWhen: "the model answers", lost: "An answer in progress stops.",
      startsAgain: "the next question to Ollama usually starts it again", comesBack: .withNextUse),
    Entry(
      "LM Studio", files: ["LM Studio.app"], "Runs AI models on this Mac.",
      busyWhen: "a model answers", lost: "An answer in progress stops."),
  ]
}
