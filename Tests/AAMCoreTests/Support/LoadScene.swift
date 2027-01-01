import AAMCore
import Foundation

/// A made-up Mac with four cores that somebody looked at twice, ten seconds apart. There is one of
/// everything that can be a group of its own.
struct LoadScene {
  static let megabyte: UInt64 = 1 << 20
  static let alpha = Project(root: "/work/alpha")
  static let beta = Project(root: "/work/beta")
  static let device = "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"

  /// A process with what it used between the two looks: CPU time, and kilobytes it read and wrote.
  static func working(
    _ pid: Int32, parent: Int32 = 1, _ path: String, _ arguments: [String] = [],
    cwd: String? = nil, cpu seconds: Double = 0, megabytes: UInt64, read: UInt64 = 0,
    written: UInt64 = 0, terminal: Bool = false
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: path, arguments: arguments, cwd: cwd,
      cpu: .milliseconds(Int(seconds * 1000)), rss: 2 * megabytes * megabyte,
      footprint: megabytes * megabyte,
      disk: DiskBytes(read: read * 1000, written: written * 1000), terminal: terminal)
  }

  /// A dev server somebody left running in the folder of a Project.
  static func vite(
    _ pid: Int32, parent: Int32 = 1, in project: Project, cpu: Double, megabytes: UInt64,
    read: UInt64 = 0
  ) -> ProcessRecord {
    working(
      pid, parent: parent, "/opt/bin/node", ["node", "\(project.root)/node_modules/.bin/vite"],
      cwd: project.root, cpu: cpu, megabytes: megabytes, read: read)
  }

  let claude = working(
    100, "/opt/bin/claude", cpu: 1, megabytes: 400, written: 10, terminal: true)
  let tests = working(
    101, parent: 100, "/opt/bin/node", ["node", "node_modules/.bin/vitest"], cpu: 8,
    megabytes: 300, read: 50)
  let codex = working(150, "/opt/bin/codex", megabytes: 100, terminal: true)
  let viteOfAlpha = vite(400, in: alpha, cpu: 2, megabytes: 200)
  let viteOfBeta = vite(450, in: beta, cpu: 1, megabytes: 500, read: 20)
  let service = working(200, "/opt/bin/opencode", cpu: 1, megabytes: 900)
  let search = working(201, parent: 200, "/opt/bin/search-mcp", megabytes: 50)
  let browser = working(
    300, "/Applications/Example Browser.app/Contents/MacOS/Example Browser", cpu: 1,
    megabytes: 600, written: 5)
  let tab = working(
    301, parent: 300,
    "/Applications/Example Browser.app/Contents/Helpers/Example Browser Helper (Renderer).app"
      + "/Contents/MacOS/Example Browser Helper (Renderer)",
    ["x", "--type=renderer"], cpu: 2, megabytes: 700)
  /// It belongs to the system, so only its resident memory is known, and nothing about the disk.
  let indexer = ProcessRecord.make(
    500, path: "/usr/libexec/indexer", cpu: .seconds(3), rss: 80 * megabyte, user: 0)
  let docker = working(
    601, "/Applications/Docker.app/Contents/MacOS/com.docker.backend", cpu: 0.5, megabytes: 150)
  let machine = working(
    600, "/usr/libexec/com.apple.Virtualization.VirtualMachine", cpu: 4, megabytes: 5000,
    read: 100, written: 300)
  let simulator = working(700, "/usr/libexec/launchd_sim", megabytes: 10)
  let phoneApp = working(
    701, parent: 700, "/Library/CoreSimulator/Phone.app/Phone", cpu: 1, megabytes: 390)
  let page = working(800, "/usr/libexec/com.apple.WebKit.WebContent", cpu: 1, megabytes: 250)

  /// What a test adds to the processes above.
  var others: [ProcessRecord] = []

  var processes: [ProcessRecord] {
    [
      claude, tests, codex, viteOfAlpha, viteOfBeta, service, search, browser, tab, indexer, docker,
      machine, simulator, phoneApp, page,
    ] + others
  }

  var fixLogin: Session {
    .make("s1", root: claude, project: Self.alpha.root, title: "Fix login")
  }
  var review: Session {
    .make("s2", root: codex, harness: .codex, project: Self.beta.root, title: "Review")
  }

  var inventory: Inventory {
    Attributor().inventory(
      of: Snapshot(takenAt: epoch.addingTimeInterval(10), processes: processes),
      sessions: [fixLogin, review],
      engines: [Engine(root: service.key, harness: .openCode, comesBack: true)])
  }

  var usage: Usage {
    // Before the first look none of them had done anything.
    Usage(
      previous: Snapshot(takenAt: epoch, processes: processes.map { .make($0.pid, disk: .zero) }),
      current: Snapshot(takenAt: epoch.addingTimeInterval(10), processes: processes))
  }

  var inducedLoad: [InducedLoad] {
    [
      InducedLoad(
        id: "virtual-machine:600", kind: .virtualMachine(tool: "Docker Desktop"),
        title: "Virtual machine of Docker Desktop",
        program: Program(
          name: "Docker Desktop", part: "virtual machine", recordedName: "Docker Desktop"),
        processes: [machine.key]),
      InducedLoad(
        id: "simulator:\(Self.device)", kind: .simulator(device: Self.device),
        title: "iOS Simulator · Phone 99",
        program: Program(name: "Simulator", part: "Phone 99", recordedName: "Simulator"),
        processes: [simulator.key, phoneApp.key]),
      InducedLoad(
        id: "web-content:com.example.browser",
        kind: .webContent(application: "com.example.browser"),
        title: "Web content of Example Browser",
        program: Program(
          name: "Example Browser", part: "page", recordedName: "Example Browser"),
        processes: [page.key]),
    ]
  }

  var programs: [ProgramShare] {
    CulpritRanker().programs(in: inventory, usage: usage, inducedLoad: inducedLoad)
  }

  /// What the whole Mac did in the same ten seconds. By the processes above it used 255 % of a
  /// core and 9,630 MB, read 17,000 bytes and wrote 31,500 bytes a second.
  func load(
    cpuPercent: Double = 75, megabytes: UInt64 = 12_000, heldMegabytes: UInt64? = nil,
    readPerSecond: Double = 20_000, writtenPerSecond: Double = 40_000
  ) -> MachineLoad {
    MachineLoad(
      takenAt: epoch.addingTimeInterval(10), startedAt: epoch, awake: .seconds(10), cores: 4,
      cpuPercent: cpuPercent,
      memory: MachineMemory(
        physical: 16_000 * Self.megabyte, used: megabytes * Self.megabyte,
        held: heldMegabytes.map { $0 * Self.megabyte }, swapUsed: 0,
        freed: 3_000 * Self.megabyte, pressure: .normal),
      readPerSecond: readPerSecond, writtenPerSecond: writtenPerSecond)
  }
}
