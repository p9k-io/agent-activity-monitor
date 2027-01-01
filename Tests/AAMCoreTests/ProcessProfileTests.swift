import AAMCore
import Foundation
import Synchronization
import Testing

/// Everything there is to say about one process, put together from what a look found.
struct ProcessProfileTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  @Test func `a profile has what every part of a look knows about the process`() throws {
    let server = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/node", arguments: Rules.dev, cwd: Scene.storefront,
      footprint: 9_000_000_000)
    let signature = CodeSignature(signer: .localOnly, identifier: "node")
    let scene = Scene.session(.working, server).with {
      $0.usage = Usage([server.key: 42, Scene.window.key: 7])
      $0.signatures = [
        "/opt/bin/node": signature, "/bin/zsh": .init(signer: .apple, identifier: nil),
      ]
      $0.slowed = [server.key]
      $0.kept = [Kept(key: server.key, name: "node", since: Scene.ago(hours: 1))]
    }

    let profile = try #require(scene.profile(of: 200))

    #expect(profile.process == server)
    #expect(profile.id == server.key)
    #expect(profile.program.name == "dev.mjs")
    #expect(profile.kind == .devServer)
    #expect(profile.belonging == BelongingTests.checkout)
    #expect(profile.evidence == .tree)
    #expect(profile.usage == ProcessUsage(ownPercent: 42))
    #expect(profile.idle == .idle(since: Scene.ago(hours: 3, minutes: 2), exactly: true))
    #expect(profile.signature == signature)
    #expect(profile.isSlowed)
    #expect(profile.isKept)
    let shell = try #require(scene.profile(of: 90))
    #expect(shell.evidence == nil)
    #expect(!shell.isSlowed)
    #expect(!shell.isKept)
    #expect(shell.usage == ProcessUsage())
  }

  @Test func `the window of a Session is a Harness, whatever its command line looks like`() {
    let scene = Scene.session(.working).with {
      $0.processes[2] = .make(
        100, parent: 90, path: "/opt/bin/node", arguments: Rules.dev, cwd: Scene.storefront,
        terminal: true)
    }

    #expect(scene.profile(of: 100)?.kind == .harness)
  }

  @Test func `there is one profile for each process, and none for one that is gone`() {
    let scene = Scene.session(.working, Rules.server)

    #expect(scene.profiler.profiles().map(\.process) == scene.processes)
    #expect(scene.profiler.profiles().allSatisfy { $0 == scene.profile(of: $0.process.pid) })
    #expect(scene.profile(of: 999) == nil)
  }

  @Test func `a process that grew says since when`() {
    let server = ProcessRecord.make(200, path: "/opt/bin/example", footprint: 9_000_000_000)
    var memory = Memory.empty
    memory.activity[server.key] = Memory.Activity(
      lastBusyAt: Scene.now, isExact: true,
      settled: .init(bytes: 2_000_000_000, at: Scene.ago(hours: 9)))
    let reading = Reading.of([server], at: Scene.now)

    let profile = ProcessProfiler(
      reading: reading, usage: Usage([:]), memory: memory, findings: [], facts: MachineFacts(),
      planner: CleanupPlanner(ownUser: 501, protected: []), now: Scene.now
    ).profile(of: 200)

    #expect(
      profile?.growth
        == MemoryGrowth(from: 2_000_000_000, to: 9_000_000_000, since: Scene.ago(hours: 9)))
  }

  // MARK: Who started it

  @Test func `the names of those above it come nearest first, and each once in a row`() {
    let scene = Scene.session(
      .working, .make(200, parent: 100, path: "/bin/zsh"),
      .make(201, parent: 200, path: "/bin/zsh"), .make(202, parent: 201, path: "/opt/bin/worker"),
      .make(1, parent: 0, path: "/sbin/launchd", user: 0))

    #expect(
      scene.profile(of: 202)?.startedBy == ["zsh", "Claude Code", "zsh", "Example Terminal"])
    #expect(scene.profile(of: 80)?.startedBy == [])
  }

  @Test func `they go on above an engine, which hangs below nothing`() {
    let engine = ProcessRecord.make(200, parent: 100, path: "/opt/bin/opencode")
    let scene = Scene.session(.working, engine, .make(201, parent: 200, path: "/opt/bin/worker"))
      .with { $0.engines = [Engine(root: engine.key, harness: .openCode, comesBack: true)] }

    #expect(
      scene.profile(of: 201)?.startedBy == ["OpenCode", "Claude Code", "zsh", "Example Terminal"])
  }

  @Test func `a virtual machine was started by the tool that holds it`() {
    #expect(VerdictDetailsTests.colima.profile(of: 200)?.startedBy == ["Lima"])
  }

  // MARK: Ports and connections

  @Test func `ports come with how many use them, as far as anybody can tell`() {
    let server = ProcessRecord.make(200, path: "/opt/bin/example")
    let foreign = ProcessRecord.make(300, path: "/opt/bin/example", user: 502)
    let scene = Scene(
      processes: [server, foreign, Scene.browser], sockets: .connecting([(70, 200)]),
      foreign: [ForeignListener(pid: 300, name: "example", port: 8080, reach: .network)])

    #expect(
      scene.profile(of: 200)?.ports
        == [PortUse(process: server, port: 3000, reach: .thisMac, clients: 1)])
    #expect(scene.profile(of: 200)?.peers == Peers(pids: [70]))
    #expect(
      scene.profile(of: 300)?.ports
        == [PortUse(process: foreign, port: 8080, reach: .network, clients: nil)])
    #expect(scene.profile(of: 70)?.ports == [])
    #expect(scene.profile(of: 70)?.peers == Peers(pids: [200]))
  }

  @Test func `whom it is connected with is left open when nobody could read that`() {
    let scene = Scene(
      processes: [
        .make(200, path: "/opt/bin/one"), .make(210, path: "/opt/bin/two"),
        .make(300, path: "/opt/bin/three", user: 502),
      ], sockets: SocketTable(unreadable: [210]))

    #expect([200, 210, 300].map { scene.profile(of: $0)?.peers } == [Peers(), nil, nil])
    #expect(scene.with { $0.sockets = nil }.profile(of: 200)?.peers == nil)
  }

  // MARK: Background items and what is odd

  @Test func `the item it belongs to is there, and what is odd about either`() {
    let odd = [
      Oddity(
        id: "1", kind: .unsigned, subject: "example", explanation: "", process: Rules.example.key),
      Oddity(
        id: "2", kind: .newItem, subject: "Example", explanation: "",
        item: "/Users/me/Library/LaunchAgents/com.example.sync.plist"),
      // It has the same label and runs for the whole Mac.
      Oddity(
        id: "3", kind: .newItem, subject: "Other", explanation: "",
        item: "/Library/LaunchDaemons/com.example.sync.plist"),
    ]
    let scene = Scene(
      processes: [Rules.example, .make(201, parent: 200, path: "/opt/bin/worker")],
      launch: Scene.item(), oddities: odd)

    #expect(scene.profile(of: 200)?.launchItem?.label == "com.example.sync")
    #expect(scene.profile(of: 200)?.oddities.map(\.id) == ["1", "2"])
    #expect(scene.profile(of: 201)?.launchItem?.label == "com.example.sync")
    #expect(scene.profile(of: 201)?.oddities == [])
  }

  @Test func `a Session that launchd itself runs has that item, and what is in it has not`() {
    let scene = Scene.session(.idle, active: 2, Rules.importJob).with {
      $0.processes[2] = .make(100, path: "/opt/bin/claude", cwd: Scene.storefront)
      $0.launch = Scene.item(pid: 100, restart: .never)
    }

    #expect(
      [100, 200].map { scene.profile(of: $0)?.launchItem?.label } == ["com.example.sync", nil])
  }

  // MARK: What uses a virtual machine

  @Test(arguments: [
    ["--debug", "shell", "web"], ["shell", "--workdir=/work", "web"],
    ["shell", "--", "web"], ["shell", "--workdir", "other", "--", "web"],
    ["--log-level", "info", "shell", "--tty=false", "web"],
    ["shell", "--shell", "/bin/sh", "web"], ["shell", "--debug", "web"],
    ["--tty=false", "shell", "--preserve-env", "--workdir", "/work", "--", "web"],
    ["--log-format=json", "shell", "--start", "web"],
    ["-y", "shell", "--sync-exclude", "one", "--sync-exclude=two", "--", "web"],
  ])
  func `Lima options leave the shell client with the one matching machine`(words: [String]) {
    let client = ProcessRecord.make(
      300, parent: 100, path: "/opt/bin/limactl", arguments: ["limactl"] + words + ["make"])
    var scene = Scene.session(.working, BelongingTests.machine, client)
    scene.inducedLoad = [
      ProposalOfMachineTests.load(200, "Lima", command: "LIMA_HOME='/work/a' limactl stop 'web'")
    ]
    #expect(scene.profile(of: 200)?.commands.map(\.belonging) == [BelongingTests.checkout])
    scene.inducedLoad.append(
      ProposalOfMachineTests.load(201, "Lima", command: "LIMA_HOME='/work/b' limactl stop 'web'"))
    #expect(scene.profile(of: 200)?.commands == [])
  }

  @Test(arguments: [
    ["shell", "--workdir", "web", "other"], ["shell", "--workdir", "web"],
    ["--log-level", "shell", "web"], ["shell", "--unknown", "web"],
    ["shell", "--shell=web", "other", "web"], ["shell", "--", "other", "web"],
    ["shell", "--help", "web"], ["shell", "--workdir", "--", "other", "web"],
    ["shell", "-h", "web"], ["--log-format", "shell", "web"],
    ["shell", "other", "--preserve-env", "web"],
  ])
  func `a Lima option value or guest command never identifies a client`(words: [String]) {
    let client = ProcessRecord.make(
      300, parent: 100, path: "/opt/bin/limactl", arguments: ["limactl"] + words)
    var scene = Scene.session(.working, BelongingTests.machine, client)
    scene.inducedLoad = [ProposalOfMachineTests.load(200, "Lima", command: "limactl stop 'web'")]
    #expect(scene.profile(of: 200)?.commands == [])
  }

  @Test(arguments: [
    "--preserve-env", "--reconnect", "--start", "--debug", "--tty", "-y", "--yes",
  ])
  func `Lima switches leave the next word as the instance`(flag: String) {
    for option in [flag, flag + "=false"] {
      #expect(limaTargetsWeb(["shell", option, "web", "other"]))
      #expect(!limaTargetsWeb(["shell", option, "other", "web"]))
    }
  }

  @Test(arguments: [
    "--allow-env", "--block-env", "--shell", "--sync", "--sync-exclude", "--workdir",
    "--log-format", "--log-level",
  ])
  func `Lima consumes exactly one option value before the instance`(flag: String) {
    #expect(limaTargetsWeb(["shell", flag, "other", "web"]))
    #expect(limaTargetsWeb(["shell", flag + "=other", "web"]))
    #expect(!limaTargetsWeb(["shell", flag, "web", "other"]))
    #expect(!limaTargetsWeb(["shell", flag, "web"]))
  }

  private func limaTargetsWeb(_ words: [String]) -> Bool {
    let client = ProcessRecord.make(
      300, parent: 100, path: "/opt/bin/limactl", arguments: ["limactl"] + words)
    var scene = Scene.session(.working, BelongingTests.machine, client)
    scene.inducedLoad = [ProposalOfMachineTests.load(200, "Lima", command: "limactl stop 'web'")]
    return scene.profile(of: 200)?.commands.map(\.belonging) == [BelongingTests.checkout]
  }

  @Test func `only the Lima shell targeting this machine counts as a client`() throws {
    func client(_ pid: Int32, _ words: String...) -> ProcessRecord {
      .make(pid, parent: 100, path: "/opt/bin/limactl", arguments: ["limactl"] + words)
    }
    var scene = Scene.session(
      .working, BelongingTests.machine, client(300, "shell", "web", "make", "test"),
      client(301, "shell", "other", "web"), client(302, "hostagent", "web"),
      client(303, "list", "shell", "web"), client(304, "shell", "--help"))
    let load = ProposalOfMachineTests.load(
      200, "Lima", command: "LIMA_HOME='/work/a' limactl stop 'web'")
    scene.inducedLoad = [load]
    let profile = try #require(scene.profile(of: 200))
    #expect(profile.commands.map(\.belonging) == [BelongingTests.checkout])
    scene.inducedLoad.append(
      ProposalOfMachineTests.load(201, "Lima", command: "LIMA_HOME='/work/b' limactl stop 'web'"))
    #expect(scene.profile(of: 200)?.commands == [])
    scene.inducedLoad = [ProposalOfMachineTests.load(200, "Lima", command: nil)]
    #expect(scene.profile(of: 200)?.commands == [])
  }

  static func docker(
    _ pid: Int32, parent: Int32 = 90, _ words: String..., after seconds: TimeInterval
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/" + words[0], arguments: words, startedAfter: seconds,
      terminal: true)
  }

  /// A Mac on which several commands use the virtual machine of a tool.
  static func commands(using tool: String?) -> Scene {
    Scene.session(
      .working, BelongingTests.machine,
      docker(300, parent: 100, "docker", "buildx", "build", ".", after: 900),
      docker(301, parent: 300, "docker-buildx", "build", ".", after: 901),
      docker(310, "docker-compose", "up", "secret-name", after: 100),
      docker(320, "docker", "secret-name", after: 500),
      docker(330, "podman", "run", "example", after: 600),
      docker(340, "container", "run", "example", after: 700),
      .make(400, path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend"),
      docker(401, parent: 400, "docker", "pull", "example", after: 50),
      .make(410, path: "/Applications/Example Editor.app/Contents/MacOS/Example Editor"),
      docker(411, parent: 410, "docker", "exec", "example", after: 1000),
      .make(350, parent: 90, path: "/opt/bin/docker", arguments: ["docker", "ps"], zombie: true)
    ).with {
      $0.inducedLoad = [
        BelongingTests.load(
          .virtualMachine(tool: tool), of: tool ?? "Virtual machine", BelongingTests.machine)
      ]
    }
  }

  func commandsOfMachine(_ tool: String?) -> [String]? {
    Self.commands(using: tool).profile(of: 200)?.commands.map {
      ([$0.program.name] + [$0.program.part].compactMap(\.self)).joined(separator: " ")
    }
  }

  @Test func `a virtual machine of containers tells who uses it, the longest running first`() {
    let commands = Self.commands(using: "Docker Desktop").profile(of: 200)?.commands

    // Neither what a command has started, nor what Docker Desktop runs for itself. And what a
    // person has called something stays out of it.
    #expect(
      commandsOfMachine("Docker Desktop")
        == ["docker-compose", "docker", "docker build", "docker exec"])
    #expect(
      commands?.map(\.belonging) == [
        BelongingTests.terminal, BelongingTests.terminal, BelongingTests.checkout,
        .application("Example Editor"),
      ])
    #expect(commands?.map(\.since) == [100, 500, 900, 1000].map { epoch.addingTimeInterval($0) })
  }

  @Test func `a command counts only for a tool whose machine it can reach`() {
    let early = ["docker-compose", "docker"]
    let late = ["docker build", "docker exec"]

    #expect(commandsOfMachine("Podman") == early + ["podman run"] + late)
    #expect(commandsOfMachine("Colima") == early + late)
    // Nothing but its own command speaks to the one of Apple.
    #expect(commandsOfMachine("container") == ["container run"])
    // Nobody knows whose machine it is, so all of them may use it.
    #expect(commandsOfMachine(nil) == early + ["podman run", "container run"] + late)
    #expect(commandsOfMachine("UTM") == [])
  }

  /// Without a tool of containers it is an Android phone, or whatever a person runs in there.
  @Test func `an emulator is used by container commands only when it is one of such a tool`() {
    func commands(_ tool: String?) -> [ContainerCommand]? {
      Self.commands(using: tool).with {
        $0.processes = $0.processes.map { process in
          process.pid == 200 ? .make(200, path: "/opt/bin/qemu-system-aarch64") : process
        }
      }.profile(of: 200)?.commands
    }

    #expect(commands(nil) == [])
    #expect(commands("Lima")?.count == 4)
  }

  @Test func `nothing but a virtual machine has commands that use it`() {
    #expect(Self.commands(using: "Docker Desktop").profile(of: 400)?.commands == [])
  }
}

/// Scripts and programs that lie in a worktree of a Project. A path does not tell that, so the
/// disk is asked, and as little as possible.
struct WorktreeSentenceTests {
  typealias Scene = VerdictScene

  /// Knows that everything in one folder belongs to a Project somewhere else, and counts how often
  /// it was asked about which folder.
  final class Worktrees: ProjectResolver {
    static let folder = "/work/_worktrees/fix-login"
    private let folders = Mutex<[String]>([])

    var asked: [String] { folders.withLock { $0 } }

    func project(for directory: String) -> Project {
      folders.withLock { $0.append(directory) }
      return Project(
        root: directory.hasPrefix(Self.folder) ? Scene.storefront : directory)
    }
  }

  static func python(_ pid: Int32, _ script: String) -> ProcessRecord {
    .make(pid, parent: 100, path: "/opt/bin/python3", arguments: ["python3", script])
  }

  @Test func `what lies in a worktree of the Project is told to be of the Project`() {
    let scene = Scene.session(
      .working, Self.python(200, Worktrees.folder + "/jobs/train.py"),
      .make(201, parent: 100, path: Worktrees.folder + "/target/debug/storefront-api"),
      Self.python(202, "/opt/tools/train.py"),
      .make(203, parent: 100, path: "/opt/tools/bin/example-tool")
    ).with { $0.projects = Worktrees() }

    #expect(scene.profile(of: 200)?.summary == "train.py, a script of storefront.")
    #expect(scene.profile(of: 201)?.summary == "A program built in storefront.")
    #expect(scene.profile(of: 202)?.summary == "Runs a program written in Python.")
    #expect(scene.profile(of: 203)?.summary == nil)
  }

  @Test func `the disk is asked once for each process, and only when the path does not tell`() {
    let worktrees = Worktrees()
    let scene = Scene.session(
      .working, Self.python(200, Worktrees.folder + "/jobs/train.py"),
      Self.python(201, Scene.storefront + "/jobs/train.py"),
      .make(202, parent: 100, path: "/opt/bin/ffmpeg"), Scene.browser,
      .make(203, path: "/opt/bin/example"),
      // Of these nobody knows a folder.
      .make(204, parent: 100, path: "example"), .make(205, parent: 100, path: "/example")
    ).with { $0.projects = worktrees }
    // Whoever looks again and again keeps what it was told.
    let places = ProjectPlaces()

    for _ in 1...3 { _ = scene.profiler(remembering: places).profiles() }

    #expect(worktrees.asked == [Worktrees.folder + "/jobs"])
  }

  @Test func `it is asked again about another process, and about another Project`() {
    let worktrees = Worktrees()
    let places = ProjectPlaces()
    let script = Worktrees.folder + "/jobs/train.py"
    let scene = Scene.session(.working, Self.python(200, script)).with { $0.projects = worktrees }
    _ = scene.profiler(remembering: places).profiles()

    let next = Scene.session(.working, Self.python(210, script)).with { $0.projects = worktrees }
    _ = next.profiler(remembering: places).profiles()
    #expect(worktrees.asked.count == 2)

    let elsewhere = next.with {
      $0.sessions = [.make("a", root: Scene.window, project: "/work/other", state: .working)]
    }
    #expect(
      elsewhere.profiler(remembering: places).profile(of: 210)?.summary
        == "Runs a program written in Python.")
  }

  @Test func `it is asked again when a process runs something else by now`() {
    let worktrees = Worktrees()
    let places = ProjectPlaces()
    func summary(of script: String) -> String? {
      Scene.session(.working, Self.python(200, script)).with { $0.projects = worktrees }
        .profiler(remembering: places).profile(of: 200)?.summary
    }

    #expect(summary(of: "/opt/tools/train.py") == "Runs a program written in Python.")
    #expect(
      summary(of: Worktrees.folder + "/jobs/train.py") == "train.py, a script of storefront.")
  }

  @Test func `what is known about a process is forgotten with it`() {
    let worktrees = Worktrees()
    let places = ProjectPlaces()
    let with = Scene.session(.working, Self.python(200, Worktrees.folder + "/jobs/train.py"))
      .with { $0.projects = worktrees }
    let without = Scene.session(.working).with { $0.projects = worktrees }

    for scene in [with, without, with] {
      _ = scene.profiler(remembering: places).profiles()
    }

    #expect(worktrees.asked.count == 2)
  }
}
