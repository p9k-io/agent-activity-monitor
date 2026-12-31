import AAMCore
import Testing

struct ServiceInventoryTests {
  @Test(arguments: ["sh.brew.example-db", "homebrew.mxcl.example-db"])
  func `Homebrew and launchd describe one item with its original start conditions`(
    label: String
  ) throws {
    let item = LaunchItem(
      label: label, file: "/example/Library/LaunchAgents/db.plist",
      program: "/opt/homebrew/opt/example-db/bin/example-db",
      restart: .afterCrash, triggers: [.load, .connection])
    let launch = LaunchInventory(
      readAt: epoch, person: .init(lastExit: [label: 0]), system: .init(),
      files: [item, item], processes: [])
    let services = ServiceInventory(launch: launch, induced: [], targets: [:])

    #expect(services.rows.count == 1)
    let row = try #require(services.rows.first)
    #expect(row.manager == .homebrew)
    #expect(row.triggerText == "Login, Incoming connection")
    #expect(row.restartText == "After a crash")
    #expect(row.launch == launch.rows.first)
    #expect(row.launch?.item == item)
    #expect(row.missingPrograms.isEmpty)
  }

  @Test func `the same label in two domains keeps each target with its own item`() throws {
    let label = "org.example.worker"
    let person = LaunchItem(
      label: label, file: "/example/Library/LaunchAgents/worker.plist",
      program: "/example/bin/worker")
    let system = LaunchItem(
      label: label, file: "/Library/LaunchDaemons/example-worker.plist",
      program: "/Volumes/ExampleDisk/bin/worker", isSystemWide: true)
    let launch = LaunchInventory(
      readAt: epoch, person: .init(), system: .init(), files: [person, system], processes: [])
    let services = ServiceInventory(
      launch: launch, induced: [],
      targets: ["/example/bin/worker": .missing, "/Volumes/ExampleDisk/bin/worker": .disconnected])

    #expect(services.rows.count == 2)
    let local = try #require(services.rows.first { $0.launch?.domain == .person })
    let shared = try #require(services.rows.first { $0.launch?.domain == .system })
    #expect(local.id != shared.id)
    #expect(local.manager == .launchd)
    #expect(local.missingPrograms == ["/example/bin/worker"])
    #expect(shared.missingPrograms.isEmpty)
  }

  @Test func `a missing listing and an unreadable target leave the item unknown`() throws {
    let item = LaunchItem(
      label: "org.example.sync", file: "/example/Library/LaunchAgents/sync.plist",
      program: "/example/bin/sync")
    let launch = LaunchInventory(
      readAt: epoch, person: nil, system: .init(), files: [item], processes: [])
    let services = ServiceInventory(
      launch: launch, induced: nil, targets: ["/example/bin/sync": .unknown])

    #expect(services.rows.count == 1)
    let row = try #require(services.rows.first)
    #expect(row.launch?.state == .unknown)
    #expect(row.target == .unknown)
    #expect(row.missingPrograms.isEmpty)
    #expect(services.unavailableSources.contains(.userJobList))
    #expect(services.unavailableSources.contains(.inducedLoad))
  }

  @Test func `Docker and Lima machines are counted once per process even with the same title`() {
    let launch = LaunchInventory(
      readAt: epoch, person: .init(), system: .init(), files: [], processes: [])
    let docker = machine("Docker Desktop", pid: 70)
    let first = machine("Lima", pid: 71)
    let second = machine("Lima", pid: 72)
    let services = ServiceInventory(
      launch: launch, induced: [docker, first, docker, second, first], targets: [:])

    #expect(services.unavailableSources.isEmpty)
    #expect(Set(services.rows.map(\.id)).count == 3)
    #expect(services.rows.filter { $0.manager == .docker }.compactMap(\.machine) == [docker])
    let machines = services.rows.filter { $0.manager == .virtualMachine }.compactMap(\.machine)
    #expect(machines.count == 2)
    #expect(machines.contains(first))
    #expect(machines.contains(second))
    #expect(services.rows.count == 3)
  }

  @Test func `search finds managers and paths but a lookalike label cannot prove Homebrew`() {
    let item = LaunchItem(
      label: "sh.brew.example", file: "/example/Library/LaunchAgents/example.plist",
      program: "/example/bin/unrelated")
    let launch = LaunchInventory(
      readAt: epoch, person: .init(), system: .init(), files: [item], processes: [])
    let services = ServiceInventory(
      launch: launch, induced: [machine("Docker Desktop", pid: 70)], targets: [:])
    #expect(services.rows(matching: "  DOCKER ").map(\.manager) == [.docker])
    #expect(services.rows(matching: "bin/unrelated").map(\.manager) == [.launchd])
    #expect(services.rows(matching: "EXAMPLE.PLIST").count == 1)
    #expect(services.rows(matching: "Homebrew").isEmpty)
    #expect(services.rows(matching: " ").count == 2)
  }

  @Test func `only the exact process joins a machine to a Background item`() throws {
    let process = ProcessRecord.make(71, startedAfter: -5)
    let launch = LaunchInventory(
      readAt: epoch, person: .init(labelByPID: [71: "org.example.machine"]), system: .init(),
      files: [], processes: [process])
    let reused = machine("Lima", pid: 71)
    let exact = machine("Lima", pid: 71, startedAfter: -5)
    let joined = ServiceInventory(launch: launch, induced: [exact], targets: [:])
    #expect(joined.rows.count == 1)
    let row = try #require(joined.rows.first)
    #expect(row.launch == launch.rows.first)
    #expect(row.machine == exact)
    let separate = ServiceInventory(launch: launch, induced: [reused], targets: [:])
    #expect(separate.rows.count == 2)
    #expect(Set(separate.rows.map(\.id)).count == 2)
    #expect(separate.rows.allSatisfy { $0.machine == nil || $0.launch == nil })
  }

  @Test func `a shared holder links each machine without merging them into the holder`() {
    let process = ProcessRecord.make(72, startedAfter: -5)
    let launch = LaunchInventory(
      readAt: epoch, person: .init(labelByPID: [72: "org.example.holder"]), system: .init(),
      files: [], processes: [process])
    let first = machine("Lima", pid: 73, holder: process.key)
    let second = machine("Lima", pid: 74, holder: process.key)
    let reused = machine("Lima", pid: 75, holder: ProcessRecord.make(72).key)
    let result = ServiceInventory(launch: launch, induced: [first, second, reused], targets: [:])
    #expect(result.rows.count == 4)
    #expect(result.rows.compactMap(\.holderLabel) == ["org.example.holder", "org.example.holder"])
    #expect(result.rows.first { $0.machine == reused }?.holderLabel == nil)
  }

  @Test func `conflicting observations cannot choose a machine by input order`() {
    let launch = LaunchInventory(
      readAt: epoch, person: .init(), system: .init(), files: [], processes: [])
    let docker = machine("Docker Desktop", pid: 73)
    let lima = machine("Lima", pid: 73)
    let result = ServiceInventory(launch: launch, induced: [docker, lima, docker], targets: [:])
    #expect(result.rows.isEmpty)
    #expect(result.unavailableSources == [.inducedLoad])
  }

  private func machine(
    _ tool: String, pid: Int32, startedAfter: Double = 0, holder: ProcessRecord.Key? = nil
  ) -> InducedLoad {
    InducedLoad(
      id: "virtual-machine:\(pid)", kind: .virtualMachine(tool: tool),
      title: "Virtual machine of \(tool)",
      program: Program(name: tool, part: "virtual machine", recordedName: tool),
      processes: [ProcessRecord.make(pid, startedAfter: startedAfter).key], holder: holder)
  }
}
