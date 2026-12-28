import AAMCore
import Foundation
import Testing

/// What takes CPU, memory and disk, as things a person knows, and what is left over.
struct LoadGroupTests {
  let scene = LoadScene()

  var groups: [LoadGroup] {
    CulpritRanker().groups(
      in: scene.inventory, usage: scene.usage, inducedLoad: scene.inducedLoad)
  }

  func group(_ title: String, in project: Project? = nil) throws -> LoadGroup {
    try #require(groups.first { $0.title == title && (project == nil || $0.project == project) })
  }

  // MARK: Everything is counted

  @Test func `the groups and what nobody can trace add up to what the whole Mac does`() {
    let (groups, load) = (groups, scene.load())
    func traced(_ resource: Resource) -> Double {
      groups.reduce(0) { $0 + $1.amount(of: resource) }
    }
    func rest(_ resource: Resource) -> Double { load.untraced(resource, besides: groups) }

    // 75 % of four cores, in percent of one core.
    #expect(traced(.cpu) == 255)
    #expect(rest(.cpu) == 45)
    #expect(traced(.cpu) + rest(.cpu) == 300)

    // The 3,000 MB that programs have freed are in neither.
    let megabyte = Double(LoadScene.megabyte)
    #expect(traced(.memory) == 9_630 * megabyte)
    #expect(rest(.memory) == 2_370 * megabyte)
    #expect(traced(.memory) + rest(.memory) == Double(load.memory.used))

    #expect(traced(.disk) == 48_500)
    #expect(rest(.disk) == 11_500)
    #expect(traced(.disk) + rest(.disk) == load.readPerSecond + load.writtenPerSecond)
  }

  @Test func `what nobody can trace is known on a Mac that has run short of memory, too`() {
    // Programs hold 9,630 MB. Of these only a part is in use, and the rest was compressed or moved
    // to the disk. The system itself holds 1,000 MB.
    let load = scene.load(megabytes: 8_000, heldMegabytes: 10_630)

    #expect(load.untraced(.memory, besides: groups) == 1_000 * Double(LoadScene.megabyte))
  }

  @Test func `every process is in exactly one group`() {
    let grouped = groups.flatMap(\.processes)

    #expect(grouped.count == scene.processes.count)
    #expect(Set(grouped) == Set(scene.processes.map(\.key)))
    #expect(Set(groups.map(\.id)).count == groups.count)
  }

  @Test func `when the groups add up to more than the whole Mac did, nothing is left over`() {
    // A child's CPU time can arrive a look late, so for one look the sum can be too high.
    let load = scene.load(cpuPercent: 60, megabytes: 9_000, readPerSecond: 0, writtenPerSecond: 0)

    #expect(Resource.allCases.map { load.untraced($0, besides: groups) } == [0, 0, 0])
  }

  // MARK: What is a group

  @Test func `a Session is one group with everything it runs`() throws {
    let group = try group("Fix login")

    #expect(group.kind == .session(scene.fixLogin.id))
    #expect(group.project == LoadScene.alpha)
    #expect(group.cpuPercent == 90)
    #expect(group.memoryBytes == 700 * LoadScene.megabyte)
    #expect(group.readPerSecond == 5_000)
    #expect(group.writtenPerSecond == 1_000)
    #expect(group.processes == [scene.claude.key, scene.tests.key])
  }

  @Test func `a Session without a title goes by its Project, a window nobody can place by itself`()
    throws
  {
    let window = LoadScene.working(160, "/opt/bin/opencode", megabytes: 80, terminal: true)
    let inventory = Attributor().inventory(
      of: Snapshot(takenAt: epoch, processes: [scene.claude, window]),
      sessions: [
        .make("s1", root: scene.claude, project: LoadScene.alpha.root),
        .make("w1", root: window, harness: .openCode, project: LoadScene.beta.root),
      ])

    let groups = CulpritRanker().groups(in: inventory, usage: Usage([:]))

    #expect(Set(groups.map(\.title)) == ["alpha", "OpenCode window"])
  }

  @Test func `the same program in two Projects makes two groups`() throws {
    let found = groups.filter { $0.title == "vite" }

    #expect(Set(found.map(\.project)) == [LoadScene.alpha, LoadScene.beta])
    #expect(found.allSatisfy { $0.kind == .program })
    #expect(try group("vite", in: LoadScene.alpha).processes == [scene.viteOfAlpha.key])
    #expect(try group("vite", in: LoadScene.beta).cpuPercent == 10)
  }

  @Test func `outside every Project a program is one group, whatever part a process is`() throws {
    let browser = try group("Example Browser")

    #expect(browser.kind == .application)
    #expect(browser.project == nil)
    #expect(browser.processes == [scene.browser.key, scene.tab.key])
    #expect(try group("indexer").kind == .program)
    // Of a process of the system only the resident memory is known.
    #expect(try group("indexer").memoryBytes == 80 * LoadScene.megabyte)
  }

  @Test func `what stays apart from the other programs says what it is`() throws {
    #expect(try group("OpenCode service").kind == .engine(.openCode))
    #expect(
      try group("OpenCode service").processes == [scene.service.key, scene.search.key])
    #expect(
      try group("Virtual machine of Docker Desktop").kind
        == .virtualMachine(tool: "Docker Desktop"))
    #expect(
      try group("iOS Simulator · Phone 99").kind == .simulator(device: LoadScene.device))
    #expect(
      try group("iOS Simulator · Phone 99").processes
        == [scene.simulator.key, scene.phoneApp.key])
    #expect(
      try group("Web content of Example Browser").kind
        == .pages(application: "com.example.browser"))
    // The application itself is not its machine.
    #expect(try group("Docker Desktop").processes == [scene.docker.key])
  }

  // MARK: Order

  @Test func `groups can be listed by each resource, the heaviest first`() {
    func first(by resource: Resource) -> [String] {
      Array(groups.sorted(by: resource).map(\.title).prefix(3))
    }

    #expect(
      first(by: .cpu) == ["Fix login", "Virtual machine of Docker Desktop", "Example Browser"])
    #expect(
      first(by: .memory)
        == ["Virtual machine of Docker Desktop", "Example Browser", "OpenCode service"])
    #expect(first(by: .disk) == ["Virtual machine of Docker Desktop", "Fix login", "vite"])
  }

  @Test func `groups that take the same always come in the same order`() {
    let idle = groups.sorted(by: .disk).filter { $0.amount(of: .disk) == 0 }

    #expect(
      idle.map(\.title) == [
        "Docker Desktop", "OpenCode service", "Review", "Web content of Example Browser",
        "iOS Simulator · Phone 99", "indexer", "vite",
      ])
  }

  // MARK: Growth

  /// Memory in which these processes had settled at so many megabytes.
  func settled(_ sizes: [(process: ProcessRecord, megabytes: UInt64)]) -> Memory {
    var memory = Memory.empty
    for (process, megabytes) in sizes {
      memory.activity[process.key] = Memory.Activity(
        lastBusyAt: epoch, isExact: false,
        settled: Memory.Settled(bytes: megabytes * LoadScene.megabyte, at: epoch))
    }
    return memory
  }

  @Test func `a group names the process that has grown the most, and from what to what`() throws {
    let small = LoadScene.vite(102, parent: 100, in: LoadScene.alpha, cpu: 0, megabytes: 3_000)
    let large = LoadScene.working(
      103, parent: 100, "/opt/bin/python3.14", ["python3.14", "/work/alpha/train.py"],
      megabytes: 9_000)
    let inventory = Attributor().inventory(
      of: Snapshot(takenAt: epoch, processes: [scene.claude, small, large, scene.indexer]),
      sessions: [scene.fixLogin])

    let groups = CulpritRanker().groups(
      in: inventory, usage: Usage([:]),
      memory: settled([(scene.claude, 390), (small, 500), (large, 2_000)]))

    let growth = try #require(groups.first { $0.title == "Fix login" }?.growth)
    #expect(growth.program.name == "train.py")
    #expect(
      growth.memory
        == MemoryGrowth(
          from: 2_000 * LoadScene.megabyte, to: 9_000 * LoadScene.megabyte, since: epoch))
    #expect(groups.first { $0.title == "indexer" }?.growth == nil)
  }

  @Test func `a virtual machine that has grown goes by its tool, an app in a simulator by itself`()
    throws
  {
    let app = LoadScene.working(
      702, parent: 700, "/Library/CoreSimulator/Example.app/Example", megabytes: 6_000)
    let memory = settled([(scene.machine, 1_000), (app, 500)])
    let simulator = InducedLoad(
      id: "simulator:x", kind: .simulator(device: nil), title: "iOS Simulator",
      program: Program(name: "Simulator", recordedName: "Simulator"),
      processes: [scene.simulator.key, app.key])

    let groups = CulpritRanker().groups(
      in: Attributor().inventory(
        of: Snapshot(takenAt: epoch, processes: [scene.machine, scene.simulator, app]),
        sessions: []),
      usage: Usage([:]), inducedLoad: [scene.inducedLoad[0], simulator], memory: memory)

    let programs = groups.sorted(by: .memory).map { $0.growth?.program.label }
    #expect(programs == ["Example", "Docker Desktop · virtual machine"])
  }
}
