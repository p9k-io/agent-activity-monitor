import AAMCore
import Testing

struct ProcessClassifierTests {
  let classifier = ProcessClassifier.standard

  @Test(arguments: [
    // MCP servers
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/playwright-mcp"], ProcessKind.mcpServer),
    ("/opt/bin/node", ["npm", "exec", "@playwright/mcp@latest"], .mcpServer),
    ("/opt/bin/node", ["npm", "exec", "chrome-devtools-mcp@latest"], .mcpServer),
    ("/opt/bin/mcp-server-darwin-arm64", ["mcp-server-darwin-arm64"], .mcpServer),
    ("/opt/bin/node", ["npm", "exec", "@modelcontextprotocol/server-memory"], .mcpServer),
    // Dev servers and watchers
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/next", "dev"], .devServer),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/vite"], .devServer),
    ("/opt/bin/node", ["node", "scripts/dev.mjs", "some-argument"], .devServer),
    ("/opt/bin/node", ["pnpm", "dev"], .devServer),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/tsc", "--watch"], .devServer),
    ("/opt/bin/python3", ["python3", "-m", "uvicorn", "app:main", "--reload"], .devServer),
    // Language servers
    ("/work/node_modules/@biomejs/cli/biome", ["biome", "__run_server"], .languageServer),
    ("/opt/bin/node", ["node", "/work/node_modules/typescript/lib/tsserver.js"], .languageServer),
    ("/opt/bin/rust-analyzer", ["rust-analyzer"], .languageServer),
    // Test runners win over the watch flag
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/vitest", "--watch"], .testRunner),
    ("/opt/bin/python3", ["python3", "-m", "pytest", "-q"], .testRunner),
    // Things that run outside a Session tree
    (
      "/System/Library/Frameworks/WebKit.framework/XPCServices/"
        + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent",
      ["com.apple.WebKit.WebContent"], .browserContent
    ),
    (
      "/Applications/Browser.app/Contents/Frameworks/Browser Helper (Renderer).app/Contents/MacOS/"
        + "Browser Helper (Renderer)", ["Browser Helper (Renderer)", "--type=renderer"],
      .browserContent
    ),
    ("/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd", [], .simulator),
    (
      "/usr/libexec/launchd_sim", ["launchd_sim", "/tmp/devices/ABCD/launchd_bootstrap"], .simulator
    ),
    (
      "/System/Library/Frameworks/Virtualization.framework/XPCServices/"
        + "com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/"
        + "com.apple.Virtualization.VirtualMachine", [], .virtualMachine
    ),
    // Everything else
    ("/bin/zsh", ["zsh", "-c", "echo done"], .other),
    ("/opt/bin/node", ["node", "build.js"], .other),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/next", "build"], .other),
  ])
  func `a process is classified by its name and arguments`(
    path: String, arguments: [String], expected: ProcessKind
  ) {
    let process = ProcessRecord.make(1, path: path, arguments: arguments)

    #expect(classifier.kind(of: process) == expected)
  }

  /// They serve nothing. They wait for files to change and tell or run something then.
  @Test(arguments: [
    ("/opt/bin/fswatch", ["fswatch", "-o", "src"]),
    ("/opt/bin/watchexec", ["watchexec", "--exts", "rs", "make"]),
    ("/opt/bin/entr", ["entr", "-r", "make"]),
    ("/opt/bin/node", ["npm", "exec", "chokidar-cli", "src", "-c", "make"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/chokidar", "src"]),
  ])
  func `what only watches files is a dev server`(path: String, arguments: [String]) {
    let process = ProcessRecord.make(1, path: path, arguments: arguments)

    #expect(classifier.kind(of: process) == .devServer)
  }

  @Test(arguments: [
    ("/opt/bin/postgres", ["postgres", "-D", "/work/data"], ProcessKind.database),
    ("/opt/bin/postgres", ["postgres: checkpointer "], .database),
    ("/opt/bin/redis-server", ["redis-server", "*:6379"], .database),
    ("/opt/bin/valkey-server", ["valkey-server"], .database),
    ("/opt/bin/mysqld", ["mysqld", "--datadir=/work/data"], .database),
    ("/opt/bin/mariadbd", ["mariadbd"], .database),
    ("/opt/bin/mongod", ["mongod", "--dbpath", "/work/data"], .database),
    // The server, whose class is named after its module, and the small program that starts it.
    (
      "/opt/jdk/bin/java",
      [
        "java", "-Xms1g", "--module-path", "/opt/search/lib", "--add-modules=jdk.net", "-m",
        "org.elasticsearch.server/org.elasticsearch.bootstrap.Elasticsearch",
      ], .database
    ),
    (
      "/opt/jdk/bin/java",
      ["java", "-cp", "/opt/search/lib/*", "org.elasticsearch.launcher.CliToolLauncher", "-d"],
      .database
    ),
  ])
  func `a server that keeps data is a database`(
    path: String, arguments: [String], expected: ProcessKind
  ) {
    #expect(classifier.kind(of: .make(1, path: path, arguments: arguments)) == expected)
  }

  @Test(arguments: [
    (
      "/opt/dotnet/dotnet",
      ["dotnet", "/opt/dotnet/sdk/10.0.100/MSBuild.dll", "/nologo", "/nodemode:1", "/low:false"]
    ),
    (
      "/opt/dotnet/dotnet",
      [
        "/opt/dotnet/dotnet", "exec", "--depsfile", "/opt/dotnet/sdk/x.deps.json",
        "/opt/dotnet/sdk/10.0.100/Roslyn/bincore/VBCSCompiler.dll", "-pipename:example",
      ]
    ),
    ("/opt/dotnet/sdk/10.0.300/MSBuild", ["MSBuild", "/nologo", "/nodemode:8"]),
    ("/opt/dotnet/sdk/10.0.300/Roslyn/bincore/VBCSCompiler", ["VBCSCompiler", "-pipename:x"]),
    (
      "/opt/jdk/bin/java",
      [
        "java", "-XX:MaxMetaspaceSize=384m", "--add-opens", "java.base/java.util=ALL-UNNAMED",
        "-cp", "/opt/gradle/lib/gradle-daemon-main-9.2.jar",
        "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "9.2",
      ]
    ),
    (
      "/opt/jdk/bin/java",
      [
        "/opt/jdk/bin/java", "-cp", "/opt/kotlin/kotlin-compiler.jar",
        "org.jetbrains.kotlin.daemon.KotlinCompileDaemon", "--daemon-compilerClasspath", "x.jar",
      ]
    ),
    // It names itself after the folder it builds.
    ("/opt/bazel/embedded_tools/jdk/bin/java", ["bazel(storefront)", "-server", "-jar", "A.jar"]),
    ("/work/node_modules/@turbo/darwin-arm64/bin/turbo", ["turbo", "--skip-infer", "daemon"]),
    ("/opt/bin/node", ["node", "/work/node_modules/nx/src/daemon/server/start.js"]),
    ("/opt/bin/node", ["node", "/work/node_modules/nx/dist/src/daemon/server/start.js"]),
  ])
  func `what waits for the next build is a build server`(path: String, arguments: [String]) {
    #expect(classifier.kind(of: .make(1, path: path, arguments: arguments)) == .buildServer)
  }

  @Test(arguments: [
    ("/Applications/Docker.app/Contents/Resources/bin/docker", ["docker", "compose", "up"]),
    ("/opt/bin/docker-compose", ["docker-compose", "compose", "up"]),
    ("/opt/bin/docker-buildx", ["docker-buildx", "buildx", "build", "."]),
    ("/opt/bin/podman", ["podman", "run", "example"]),
    ("/opt/bin/nerdctl", ["nerdctl", "ps"]),
    ("/usr/local/bin/container", ["container", "run", "example"]),
    ("/opt/bin/act", ["act", "push"]),
    // What it asks for inside the container does not make it something else.
    ("/opt/bin/docker", ["docker", "run", "-w", "/app", "example", "npm", "run", "dev"]),
    ("/opt/bin/docker", ["docker", "compose", "up", "--watch"]),
    ("/opt/bin/docker", ["docker", "exec", "-i", "web", "biome", "lsp-proxy"]),
  ])
  func `a command that controls containers has a kind of its own`(
    path: String, arguments: [String]
  ) {
    #expect(classifier.kind(of: .make(1, path: path, arguments: arguments)) == .container)
  }

  @Test(arguments: [
    ("/opt/bin/qemu-system-aarch64", ["qemu-system-aarch64", "-m", "4096"]),
    ("/opt/bin/qemu-system-x86_64", ["qemu-system-x86_64", "-m", "4096"]),
    ("/opt/bin/vfkit", ["vfkit"]),
    ("/opt/bin/krunkit", ["krunkit", "--memory", "2048"]),
    ("/opt/libexec/podman/gvproxy", ["gvproxy", "-mtu", "1500"]),
    ("/opt/bin/limactl", ["limactl", "hostagent", "--pidfile", "/work/ha.pid", "example"]),
    ("/opt/bin/colima", ["colima", "daemon", "start"]),
    ("/opt/lib/tart.app/Contents/MacOS/tart", ["tart", "run", "example"]),
    ("/opt/bin/lume", ["lume", "run", "example"]),
    // Whoever asks this server for a machine gets one in it.
    ("/opt/bin/lume", ["lume", "serve", "--port", "7777"]),
    (orbStackHelper, [orbStackHelper, "vmgr", "-build-id", "1"]),
    (ProposalOfMachineTests.engines[0], []), (ProposalOfMachineTests.engines[1], []),
    (
      ProposalOfMachineTests.utm().executablePath,
      ProposalOfMachineTests.utm("qemu-x86_64-softmmu").arguments
    ),
  ])
  func `a virtual machine and what keeps it alive are one kind`(path: String, arguments: [String]) {
    #expect(classifier.kind(of: .make(1, path: path, arguments: arguments)) == .virtualMachine)
  }

  static let orbStackHelper =
    "/Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper.app/Contents/MacOS/"
    + "OrbStack Helper"

  @Test(arguments: [
    // The program does other things as well, and then it runs no machine.
    (orbStackHelper, [orbStackHelper, "ssh-agent-proxy"]), (orbStackHelper, [orbStackHelper]),
    ("/opt/lib/tart.app/Contents/MacOS/tart", ["tart", "pull", "example"]),
    (
      ProposalOfMachineTests.utm().executablePath,
      ProposalOfMachineTests.utm("qemu-img").arguments
    ),
    (ProposalOfMachineTests.utm().executablePath, ["QEMULauncher"]),
  ])
  func `a program that also runs machines is none for whatever else it does`(
    path: String, arguments: [String]
  ) {
    #expect(classifier.kind(of: .make(1, path: path, arguments: arguments)) == .other)
  }

  @Test(arguments: [
    // Only the program itself counts, and a build that is running is no server for the next one.
    ("/opt/bin/node", ["node", "scripts/docker.js"]),
    ("/bin/bash", ["bash", "scripts/container"]),
    ("/opt/bin/python3", ["python3", "tools/postgres.py"]),
    ("/Applications/Postgres.app/Contents/MacOS/Postgres", ["Postgres"]),
    ("/opt/jdk/bin/java", ["java", "-cp", "app.jar", "com.example.Container"]),
    ("/opt/jdk/bin/java", ["java", "-cp", "GradleDaemon", "com.example.Main", "GradleDaemon"]),
    ("/opt/bin/bazel", ["bazel", "build", "//..."]),
    ("/opt/dotnet/dotnet", ["dotnet", "/opt/dotnet/sdk/10.0.100/MSBuild.dll", "app.sln"]),
    ("/opt/bin/turbo", ["turbo", "run", "build"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/tsc", "--noEmit"]),
    // It fetches an image, or tells which there are, and no machine runs in it.
    ("/opt/bin/tart", ["tart", "pull", "example"]),
    ("/opt/bin/lume", ["lume", "ls"]),
  ])
  func `a program that only shares a name with one of them is not taken for it`(
    path: String, arguments: [String]
  ) {
    #expect(classifier.kind(of: .make(1, path: path, arguments: arguments)) == .other)
  }

  @Test(arguments: [
    ("/work/node_modules/@typescript/native/tsgo", ["tsgo", "--lsp", "--stdio"]),
    ("/work/node_modules/@typescript/native/tsgo", ["tsgo"]),
    ("/work/node_modules/@typescript/native/tsc", ["tsc", "--lsp", "--stdio"]),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/tsc", "--lsp", "--stdio"]),
  ])
  func `TypeScript 7 serves an editor by itself`(path: String, arguments: [String]) {
    #expect(classifier.kind(of: .make(1, path: path, arguments: arguments)) == .languageServer)
  }

  @Test func `a compiler that watches files is still a Dev server`() {
    let watching = ProcessRecord.make(1, path: "/opt/bin/tsgo", arguments: ["tsgo", "--watch"])

    #expect(classifier.kind(of: watching) == .devServer)
  }

  @Test(arguments: [
    "Example Browser Helper (Renderer)", "Example Browser Helper (GPU)",
    "Example Browser Helper (Aperitif Renderer)", "Example Browser Helper (Aperitif GPU)",
  ])
  func `a browser's helper is known by its name alone`(name: String) {
    let helper = ProcessRecord.make(
      1,
      path: "/Applications/Example Browser.app/Contents/Helpers/\(name).app/Contents/MacOS/\(name)")

    #expect(classifier.kind(of: helper) == .browserContent)
  }

  @Test func `a folder that is run is known by its name`() {
    let process = ProcessRecord.make(
      1, path: "/opt/bin/node", arguments: ["node", "/work/tools/vite/"])

    #expect(classifier.kind(of: process) == .devServer)
  }

  @Test func `a word that merely contains mcp is not an MCP server`() {
    let process = ProcessRecord.make(1, path: "/opt/bin/node", arguments: ["node", "tcmcpx.js"])

    #expect(classifier.kind(of: process) == .other)
  }

  @Test func `a word that contains mcp does not hide a whole one after it`() {
    let process = ProcessRecord.make(
      1, path: "/opt/bin/node", arguments: ["node", "tcmcpx-mcp.js"])

    #expect(classifier.kind(of: process) == .mcpServer)
  }
}
