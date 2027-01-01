import AAMCore
import Testing

struct ProgramCatalogTests {
  let catalog = ProgramCatalog.standard

  static let browser = "/Applications/Example Browser.app"
  static let helpers = browser + "/Contents/Frameworks/Example Browser Framework.framework/Helpers/"

  /// The path of a helper, which is a bundle of its own.
  static func helper(_ name: String) -> String { helpers + "\(name).app/Contents/MacOS/\(name)" }
  static func firefox(_ name: String) -> String {
    browser + "/Contents/MacOS/\(name).app/Contents/MacOS/\(name)"
  }

  func program(_ path: String, _ arguments: [String] = [], cwd: String? = nil) -> Program {
    catalog.program(of: .make(1, path: path, arguments: arguments, cwd: cwd))
  }

  func note(_ path: String, _ arguments: [String] = [], cwd: String? = nil) -> ProgramNote? {
    catalog.note(on: .make(1, path: path, arguments: arguments, cwd: cwd))
  }

  // MARK: Applications

  @Test(arguments: [
    ("/Applications/Example Browser.app", "Example Browser"),
    ("/Applications/Docker.app", "Docker Desktop"),
    ("/Applications/Xcode-beta.app", "Xcode-beta"),
    ("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app", "Safari"),
  ])
  func `an application has one name, by its bundle and by its main process`(
    bundle: String, name: String
  ) {
    let file = bundle.split(separator: "/").last.map { $0.dropLast(".app".count) } ?? ""

    #expect(catalog.name(ofApplication: bundle) == name)
    #expect(program("\(bundle)/Contents/MacOS/\(file)").name == name)
  }

  static let playwright = "/Users/me/Library/Caches/ms-playwright/"

  static let parts: [(path: String, arguments: [String], part: String?)] = [
    (browser + "/Contents/MacOS/Example Browser", [], nil),
    (helper("Example Browser Helper (Renderer)"), ["x", "--type=renderer"], "page"),
    (helper("Example Browser Helper (Aperitif Renderer)"), [], "page"),
    (helper("Example Browser Helper"), ["x", "--type=gpu-process"], "graphics"),
    (helper("Example Browser Helper (Aperitif GPU)"), [], "graphics"),
    (
      helper("Example Browser Helper"),
      ["x", "--type=utility", "--utility-sub-type=network.mojom.NetworkService"], "network"
    ),
    (
      helper("Example Browser Helper"),
      ["x", "--type=utility", "--utility-sub-type=storage.mojom.StorageService"], "helper"
    ),
    (helper("Example Browser Helper (Plugin)"), [], "helper"),
    // Firefox tells the job of a helper in the last argument.
    (firefox("plugin-container"), ["x", "-appDir", "y", "org.example.1", "3", "tab"], "page"),
    (firefox("Example Browser GPU Helper"), ["x", "org.example.1", "1", "gpu"], "graphics"),
    (firefox("plugin-container"), ["x", "org.example.1", "2", "socket"], "network"),
    (firefox("plugin-container"), ["x", "org.example.1", "4", "rdd"], "helper"),
    (helpers + "chrome_crashpad_handler", [], "chrome_crashpad_handler"),
    (browser + "/Contents/MacOS/crashpad_handler", [], "crashpad_handler"),
    (browser + "/Contents/PlugIns/runtime/Contents/Home/bin/java", ["java", "-jar", "x"], "java"),
  ]

  @Test(arguments: parts)
  func `a process of an application has its name and tells its part`(
    path: String, arguments: [String], part: String?
  ) {
    let program = program(path, arguments)

    #expect(program.name == "Example Browser")
    #expect(program.part == part)
    #expect(program.recordedName == "Example Browser")
  }

  @Test func `the main program of an application need not have its name`() {
    let program = program("/Applications/Example Editor.app/Contents/MacOS/Electron")

    #expect(program.name == "Example Editor")
    #expect(program.part == nil)
  }

  @Test func `the name and the part are told together`() {
    #expect(
      program(Self.helper("Example Browser Helper (GPU)")).label == "Example Browser · graphics")
    #expect(program(Self.browser + "/Contents/MacOS/Example Browser").label == "Example Browser")
  }

  @Test(
    arguments: [
      (
        playwright + "chromium-1200/chrome-mac/Chromium.app/Contents/MacOS/Chromium", [],
        "Playwright browser", nil
      ),
      (
        playwright + "chromium_headless_shell-1200/chrome-mac/chrome-headless-shell",
        ["x", "--type=renderer"], "Playwright browser", "page"
      ),
      (
        "/Users/me/.cache/puppeteer/chrome/mac_arm-140/chrome-mac-arm64/"
          + "Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing", [],
        "Puppeteer browser", nil
      ),
      // Playwright's own WebKit keeps its helpers next to the application.
      (
        playwright + "webkit-2200/com.apple.WebKit.WebContent.xpc/Contents/MacOS/"
          + "com.apple.WebKit.WebContent.Development", [], "Playwright browser", "page"
      ),
      (
        playwright + "webkit-2200/com.apple.WebKit.GPU.xpc/Contents/MacOS/"
          + "com.apple.WebKit.GPU.Development", [], "Playwright browser", "graphics"
      ),
      (
        playwright + "webkit-2200/com.apple.WebKit.Networking.xpc/Contents/MacOS/"
          + "com.apple.WebKit.Networking.Development", [], "Playwright browser", "network"
      ),
      (
        playwright + "webkit-2200/com.apple.WebKit.Model.xpc/Contents/MacOS/"
          + "com.apple.WebKit.Model.Development", [], "Playwright browser", "helper"
      ),
      (playwright + "ffmpeg-1011/ffmpeg-mac", [], "ffmpeg-mac", nil),
      // Playwright keeps its browsers wherever a person tells it to.
      (
        "/work/browsers/webkit-2200/com.apple.WebKit.GPU.xpc/Contents/MacOS/"
          + "com.apple.WebKit.GPU.Development", [], "Playwright browser", "graphics"
      ),
      (
        "/work/browsers/firefox-1490/firefox/Nightly.app/Contents/MacOS/firefox", [],
        "Playwright browser", nil
      ),
    ] as [(String, [String], String, String?)])
  func `the browser of a test tool is told apart from one a person opened`(
    path: String, arguments: [String], name: String, part: String?
  ) {
    let program = program(path, arguments)

    #expect(program.name == name)
    #expect(program.part == part)
  }

  @Test func `the machine of an application is told apart from its other helpers`() {
    for path in ProposalOfMachineTests.engines {
      #expect(program(path).label == "Docker Desktop · virtual machine")
      #expect(note(path)?.lost == "Running containers stop. What they keep in volumes stays.")
    }
  }

  @Test func `a known tool an application brought along is explained by what it does`() {
    let git = "/Applications/Example Editor.app/Contents/Resources/git/git"

    #expect(program(git, ["git", "status"]).label == "Example Editor · git")
    #expect(note(git, ["git", "status"]) == note("/opt/bin/git", ["git", "status"]))
    #expect(
      note(git, ["git", "fsmonitor--daemon", "run"])
        == note("/opt/bin/git", ["git", "fsmonitor--daemon", "run"]))
    #expect(note(git, ["git", "status"]) != note(git, ["git", "fsmonitor--daemon", "run"]))
  }

  @Test func `a tool that lies in an application has its own name`() {
    let docker = "/Applications/Docker.app/Contents"
    let cmux = "/Applications/cmux.app/Contents"

    #expect(program(docker + "/Resources/bin/docker", ["docker", "ps"]).label == "docker")
    #expect(program(docker + "/MacOS/com.docker.backend").label == "Docker Desktop")
    #expect(
      program(docker + "/MacOS/Docker Desktop.app/Contents/MacOS/Docker Desktop").label
        == "Docker Desktop")
    #expect(program(cmux + "/Resources/bin/cmux", ["cmux", "send"]).label == "cmux command")
    #expect(program(cmux + "/MacOS/cmux").label == "cmux")
  }

  @Test func `a tool from Xcode is not Xcode, and an application inside it is its own`() {
    let xcode = "/Applications/Xcode-beta.app/Contents"
    let toolchain = xcode + "/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/"

    #expect(program(xcode + "/MacOS/Xcode").label == "Xcode-beta")
    #expect(program(toolchain + "swift-frontend").label == "swift-frontend")
    #expect(
      program(xcode + "/Developer/Applications/Simulator.app/Contents/MacOS/Simulator").label
        == "Simulator")
    #expect(
      program(
        xcode + "/SharedFrameworks/SwiftBuild.framework/PlugIns/SWBBuildService.bundle/Contents/"
          + "MacOS/SWBBuildService"
      ).label == "Xcode-beta · build service")
  }

  // MARK: Files

  @Test(arguments: [
    ("/Users/me/.local/share/claude/versions/2.1.358", "Claude Code"),
    ("/Users/me/.local/share/example-tool/versions/3.2.1", "example-tool"),
    ("/opt/example-tool/2.0.0-beta.1/bin/2.0.0-beta.1", "example-tool"),
    ("/work/storefront/target/debug/storefront-api", "storefront-api"),
    ("/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd", "backboardd"),
    // Of another user's process only a title may be known, and that can hold more than a name.
    ("postgres: abc storefront 127.0.0.1(5000) idle", "PostgreSQL"),
    ("example: abc", "example"),
    ("Example Helper", "Example Helper"),
  ])
  func `any other program has the name of its file, or of what the file is a version of`(
    path: String, name: String
  ) {
    let program = program(path)

    #expect(program.name == name)
    #expect(program.recordedName == name)
  }

  @Test func `the parts of Spotlight are one program`() {
    let names = ["mds", "mds_stores", "mdworker", "mdworker_shared", "mdbulkimport"]
    let programs = names.map { program("/System/Library/Frameworks/\($0)") }

    #expect(Set(programs.map(\.name)) == ["Spotlight"])
    #expect(Set(programs.map(\.recordedName)) == ["Spotlight"])
    #expect(programs[1].part == "index storage")
    #expect(Set(programs.map(\.part)).count == 4)
  }

  // MARK: Commands of a program

  static let containerCommands: [(arguments: [String], part: String?)] = [
    (["docker", "build", "."], "build"),
    (["docker", "buildx", "build", "--push", "."], "build"),
    (["docker", "buildx", "--builder", "example", "bake"], "bake"),
    (["docker", "--context", "example", "compose", "-f", "a.yml", "up"], "compose"),
    (["docker", "container", "run", "example"], "run"),
    (["docker", "exec", "-it", "web", "sh"], "exec"),
    // Only these are told. Anything else may be the name of something.
    (["docker", "ps"], nil), (["docker", "login", "-u", "me"], nil), (["docker"], nil),
    (["docker", "example", "run"], nil),
  ]

  @Test(arguments: containerCommands)
  func `a container command tells which of a few things it does`(
    arguments: [String], part: String?
  ) {
    let program = program("/opt/bin/docker", arguments)

    #expect(program.name == "docker")
    #expect(program.part == part)
    #expect(program.recordedName == "docker")
  }

  static let jobs: [(path: String, arguments: [String], label: String)] = [
    ("/opt/bin/opencode", ["opencode"], "OpenCode"),
    ("/opt/bin/opencode", ["opencode", "serve", "--port", "4096"], "OpenCode · server"),
    ("/opt/bin/node", ["node", "/opt/bin/opencode", "serve"], "OpenCode · server"),
    ("/opt/bin/opencode", ["opencode", "run", "serve"], "OpenCode"),
    ("/usr/bin/git", ["git", "status"], "git"),
    ("/opt/bin/git", ["git", "-C", "/work/a", "fsmonitor--daemon", "run"], "git file watcher"),
    ("/opt/bin/adb", ["adb", "-L", "tcp:5037", "fork-server", "server"], "adb server"),
    ("/opt/bin/adb", ["adb", "logcat"], "adb"),
    ("/opt/bin/turbo", ["turbo", "--skip-infer", "daemon"], "turbo daemon"),
    ("/opt/bin/turbo", ["turbo", "run", "build"], "turbo"),
    ("/opt/bin/dotnet", ["dotnet", "/sdk/MSBuild.dll", "/nologo", "/nodemode:1"], "MSBuild node"),
    ("/opt/bin/dotnet", ["dotnet", "/sdk/MSBuild.dll", "app.sln"], "MSBuild"),
    (
      "/opt/bin/node", ["node", "/work/node_modules/nx/dist/src/daemon/server/start.js"],
      "nx daemon"
    ),
    ("/opt/bin/node", ["node", "/work/node_modules/nx/bin/nx.js", "build"], "nx"),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/tsc", "--lsp"], "TypeScript server"),
    ("/opt/bin/node", ["node", "/work/node_modules/.bin/tsc", "--noEmit"], "tsc"),
  ]

  @Test(arguments: jobs)
  func `a program with several jobs is known by the one it does`(
    path: String, arguments: [String], label: String
  ) {
    #expect(program(path, arguments).label == label)
  }

  /// The desktop application brings a copy of the program and starts the shared server from that.
  @Test(arguments: ["opencode", "opencode-cli", "opencode-cli-dev"])
  func `OpenCode is known by every name its program has`(name: String) {
    for folder in [
      "/opt/bin/", "/Applications/OpenCode.app/Contents/Resources/",
      "/Users/me/Library/Application Support/ai.opencode.desktop/cli/9.9.9-arm64/",
    ] {
      for path in [folder + name, folder + name + ".exe"] {
        #expect(program(path, [path, "--session", "ses_a"]).label == "OpenCode", "\(path)")
        #expect(
          program(path, [path, "serve", "--service"]).label == "OpenCode · server", "\(path)")
      }
    }
  }

  static let processManagers: [(path: String, arguments: [String], label: String)] = [
    // The daemon writes this over its command line.
    ("/opt/bin/node", ["PM2 v5.4.2: God Daemon (/Users/me/.pm2)"], "PM2"),
    ("/opt/bin/bun", ["bun", "/opt/lib/node_modules/pm2/lib/Daemon.js"], "PM2"),
    ("/opt/bin/node", ["node", "/opt/bin/pm2-runtime", "start", "server.js"], "PM2"),
    ("/opt/bin/node", ["node", "/work/node_modules/pm2/bin/pm2-runtime", "server.js"], "PM2"),
    (
      "/opt/bin/node", ["node", "/opt/bin/pm2", "start", "server.js", "--no-daemon"],
      "PM2 · in the foreground"
    ),
    (
      "/opt/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python",
      ["/opt/bin/python3.14", "/opt/bin/supervisord", "-c", "/work/supervisord.conf"],
      "supervisord"
    ),
    ("/opt/bin/python3", ["python3", "-m", "supervisor.supervisord", "-n"], "supervisord"),
    ("/opt/bin/node", ["node", "/opt/bin/forever", "server.js"], "forever"),
    (
      "/opt/bin/node", ["/opt/bin/node", "/opt/lib/node_modules/forever/bin/monitor", "server.js"],
      "forever"
    ),
  ]

  @Test(arguments: processManagers)
  func `what starts other programs again is known however it was started`(
    path: String, arguments: [String], label: String
  ) {
    #expect(program(path, arguments).label == label)
    #expect(ProgramCatalog.processManagers.contains(program(path, arguments).name))
  }

  @Test func `every program that does so is among those above`() {
    let known = Self.processManagers.map { program($0.path, $0.arguments).name }

    #expect(Set(known) == ProgramCatalog.processManagers)
  }

  @Test(arguments: [
    // PM2 starts a script this way, and that writes its own name over it.
    (["node", "/opt/lib/node_modules/pm2/lib/ProcessContainerFork.js"], "ProcessContainerFork.js"),
    (["node /work/storefront/node_modules/.bin/vite"], "vite"),
    // This only tells the daemon something, or shows what it says.
    (["node", "/opt/bin/pm2", "logs"], "pm2"),
  ])
  func `neither what PM2 runs nor a command for it is PM2`(arguments: [String], label: String) {
    #expect(program("/opt/bin/node", arguments).label == label)
  }

  @Test func `a script of the person's own is not taken for a tool of the same name`() {
    let own = program("/opt/bin/node", ["node", "/work/storefront/tools/vite.mjs"])

    #expect(own.name == "vite.mjs")
    #expect(own.recordedName == "node")
  }

  @Test(arguments: ["go", "make", "find", "container", "cargo"])
  func `a script without an ending is not taken for a tool that is no script`(name: String) {
    let own = program("/bin/bash", ["bash", "/work/storefront/tools/" + name])

    #expect(own.name == name)
    #expect(own.recordedName == "bash")
  }

  // MARK: Notes

  @Test func `a program of macOS is explained only where macOS keeps it`() {
    let name = "/mds_stores"
    let system = "/System/Library/Frameworks/CoreServices.framework/Metadata.framework/Support"

    // Apple does not document it, so the sentence does not claim more than what is known.
    #expect(
      note(system + name)?.summary == "Usually keeps the Spotlight search index stored on disk.")
    #expect(note("/Users/me/bin" + name) == nil)
    #expect(note("mds_stores") == nil)
    #expect(program("/Users/me/bin" + name).label == "mds_stores")
  }

  /// Which of the two holds them depends on the version of macOS.
  @Test(arguments: ["ControlCenter", "AirPlay Receiver"])
  func `whoever finds ports 5000 and 7000 taken is told how to free them`(name: String) {
    let path = "/System/Library/CoreServices/\(name).app/Contents/MacOS/\(name)"

    let summary = note(path)?.summary

    #expect(summary?.contains("ports 5000 and 7000") == true)
    #expect(summary?.contains("switch off AirPlay Receiver in System Settings") == true)
  }

  @Test func `a developer's helper is explained wherever it was installed`() {
    let summary = note("/opt/bin/adb", ["adb", "fork-server", "server"])?.summary

    #expect(summary != nil)
    #expect(note("/Users/me/sdk/adb", ["adb", "fork-server", "server"])?.summary == summary)
  }

  @Test func `a script nobody knows has no note, whatever runs it`() {
    #expect(note("/opt/bin/python3", ["python3", "train.py"]) == nil)
    #expect(note("/opt/bin/pnpm", ["pnpm", "dev"]) == nil)
    #expect(note("/work/storefront/target/debug/storefront-api") == nil)
  }

  @Test func `an interpreter with nothing to name it by is explained itself`() {
    #expect(note("/bin/zsh", ["-zsh"])?.summary.contains("terminal") == true)
    #expect(
      note("/opt/bin/python3", ["python3", "-c", "abc"])?.summary
        == "Runs a program written in Python.")
  }

  @Test func `an MCP server is known by its kind`() {
    let server = ProcessRecord.make(
      1, path: "/opt/bin/node", arguments: ["node", "/work/node_modules/.bin/example-mcp"])
    // A shell that only starts one is still a shell.
    let shell = ProcessRecord.make(
      2, path: "/bin/sh", arguments: ["sh", "-c", "example-mcp --token abc"])

    #expect(catalog.program(of: server).name == "example-mcp")
    #expect(catalog.program(of: server).recordedName == "MCP server")
    #expect(catalog.note(on: server)?.summary.contains("AI agent") == true)
    #expect(catalog.program(of: shell).name == "sh")
    #expect(
      catalog.note(on: shell)?.summary == catalog.note(on: .make(3, path: "/bin/sh"))?.summary)
  }

  @Test func `an MCP server that needs no interpreter is one too`() {
    let path = "/opt/bin/mcp-server-darwin-arm64"

    #expect(note(path)?.summary.contains("AI agent") == true)
    #expect(program(path).name == "mcp-server-darwin-arm64")
  }

  @Test func `whatever runs inside a simulator says so`() {
    let path = "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd"

    #expect(note(path)?.summary.contains("simulator") == true)
  }

  @Test func `an interpreter an application brought along is a part of that application`() {
    #expect(note("/Applications/Example Ledger.app/Contents/jre/bin/java", ["java"]) == nil)
  }

  // MARK: Names that were learned

  @Test func `names learned beforehand are the ones it gives anyway`() {
    let processes = LoadScene().processes
    var learned = catalog
    learned.learn(processes)

    #expect(processes.map(learned.program) == processes.map(catalog.program))
    #expect(processes.map(learned.note) == processes.map(catalog.note))
  }

  @Test func `a process that went on as another program is called what it is now`() {
    let shell = ProcessRecord.make(1, path: "/bin/zsh", arguments: ["zsh"])
    // The same process, after it has replaced its program and then only the script it runs.
    let server = ProcessRecord.make(
      1, path: "/opt/bin/node", arguments: ["node", "/work/serve.js"])
    let worker = ProcessRecord.make(1, path: "/opt/bin/node", arguments: ["node", "/work/pack.js"])
    var learned = catalog

    learned.learn([shell])
    #expect(learned.program(of: server).name == "serve.js")
    learned.learn([server])
    #expect(learned.program(of: server).name == "serve.js")
    #expect(learned.program(of: worker).name == "pack.js")

    // A launcher hands its arguments on to the program it stands for.
    learned.learn([.make(1, path: "/opt/shims/launcher", arguments: ["indexer"])])
    let launched = ProcessRecord.make(1, path: "/opt/tools/indexer", arguments: ["indexer"])
    #expect(learned.program(of: launched).name == "indexer")
  }

  @Test func `a name that says nothing by itself follows the folder a process works in`() {
    func server(in folder: String) -> ProcessRecord {
      .make(1, path: "/opt/bin/node", arguments: ["node", "server.js"], cwd: folder)
    }
    var learned = catalog
    learned.learn([server(in: "/work/alpha")])

    let moved = server(in: "/work/beta")
    #expect(learned.program(of: moved) == catalog.program(of: moved))
    #expect(learned.program(of: moved) != catalog.program(of: server(in: "/work/alpha")))
  }
}
