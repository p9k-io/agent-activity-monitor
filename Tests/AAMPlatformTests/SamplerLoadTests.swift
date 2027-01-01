import AAMCore
import AAMPlatform
import Foundation
import Testing

/// What a look says about the load of the whole Mac: who makes it, how much nobody can trace, and
/// whether it is too much. The Mac is made up, has four cores and is looked at every ten seconds.
struct SamplerLoadTests {
  static let megabyte: UInt64 = 1 << 20
  static let hour: TimeInterval = 3600

  /// What runs after so many seconds: a Session with its tests, the machine Docker Desktop runs
  /// its containers in, and a program of the system.
  static func processes(after seconds: Double, testsHold megabytes: UInt64 = 300) -> [ProcessRecord]
  {
    let written = DiskBytes(read: 0, written: UInt64(seconds * 1_500))
    return [
      .make(
        100, path: "/opt/bin/claude", cpu: .seconds(0.1 * seconds), footprint: 400 * megabyte,
        startedAfter: -hour),
      .make(
        101, parent: 100, path: "/opt/bin/node", arguments: ["node", "node_modules/.bin/vitest"],
        cpu: .seconds(2.4 * seconds), footprint: megabytes * megabyte, disk: written,
        startedAfter: -hour),
      .make(
        600, path: "/usr/libexec/com.apple.Virtualization.VirtualMachine", cwd: "/",
        cpu: .seconds(1.1 * seconds), footprint: 5_000 * megabyte, startedAfter: -hour,
        terminal: false),
      .make(
        500, path: "/usr/libexec/indexer", cwd: "/", rss: 80 * megabyte, user: 0,
        startedAfter: -hour, terminal: false),
    ]
  }

  /// What the whole Mac has counted by then. It works at 95 % of its power.
  static func counters(
    after seconds: Double, pressure: MemoryPressure = .normal
  ) -> MachineCounters {
    MachineCounters(
      takenAt: epoch.addingTimeInterval(seconds), startedAt: epoch.addingTimeInterval(-hour),
      awake: .seconds(seconds), cores: 4, busyTicks: UInt64(seconds * 380),
      totalTicks: UInt64(seconds * 400),
      disk: DiskBytes(read: UInt64(seconds * 500), written: UInt64(seconds * 2_000)),
      memory: MachineMemory(
        physical: 16_000 * megabyte, used: 6_000 * megabyte, swapUsed: 0,
        freed: 1_000 * megabyte, pressure: pressure))
  }

  /// A look at each of these, ten seconds apart.
  func looks(
    _ count: Int, at processes: (Double) -> [ProcessRecord] = { processes(after: $0) },
    machine: (Double) -> MachineCounters? = { counters(after: $0) },
    detail: (Double) -> SampleDetail = { _ in [] }
  ) async -> [Sample] {
    let times = (0..<count).map { Double($0) * 10 }
    let source = ScriptedSource(
      times.map { Snapshot(takenAt: epoch.addingTimeInterval($0), processes: processes($0)) })
    let disk = "/Users/dev/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
    let sampler = Sampler(
      source: source,
      observer: Observer(
        source: source, adapters: [ClaudeLike()],
        linkers: [VirtualMachineLinker(files: DeclaredOpenFiles(byPID: [600: [disk]]))]),
      machine: ScriptedMachine(times.map(machine)), store: nil, ownUser: 501)
    var samples: [Sample] = []
    for time in times { samples.append(await sampler.tick(detail(time))) }
    return samples
  }

  @Test func `every look says who takes what, and how much of it nobody can trace`() async throws {
    let samples = await looks(2)
    let (first, second) = (samples[0], samples[1])

    let titles = second.groups.sorted(by: .cpu).map(\.title)
    #expect(titles == ["alpha", "Virtual machine of Docker Desktop", "indexer"])
    #expect(second.culprits.map(\.culprit) == Array(second.groups.sorted(by: .cpu).prefix(2)))

    let machine = try #require(second.machine)
    let rests = [second.untracedCPU, second.untracedMemory, second.untracedDisk]
    // 95 % of four cores, of which 250 and 110 % are known. 6,000 MB, of which 5,780 are known.
    // 2,500 bytes a second, of which the tests have written 1,500.
    #expect(rests == [20, 220 * Double(Self.megabyte), 1_000])
    for (resource, rest) in zip(Resource.allCases, rests) {
      let traced = second.groups.reduce(0) { $0 + $1.amount(of: resource) }
      #expect(traced + rest == machine.amount(of: resource))
    }

    // At the first look nothing is measured yet, but everybody already holds memory.
    #expect(first.groups.sorted(by: .memory).first?.title == "Virtual machine of Docker Desktop")
    #expect([first.untracedCPU, first.untracedMemory, first.untracedDisk] == [0, 0, 0])
  }

  /// The window can stay with such a look for hours, when nobody can see it any more.
  @Test func `a look tells everything the window shows when it is asked for it, but not the first`()
    async
  {
    let samples = await looks(4, detail: { $0 == 20 ? [] : .profiles })

    #expect(samples.map(\.isComplete) == [false, true, false, true])
  }

  @Test func `a group names the program in it that takes more and more memory`() async {
    let samples = await looks(3) { seconds in
      Self.processes(after: seconds, testsHold: seconds < 20 ? 1_000 : 5_000)
    }

    let growth = samples.map { sample in sample.groups.compactMap(\.growth) }
    #expect(growth[1].isEmpty)
    #expect(growth[2].map(\.program.name) == ["vitest"])
    #expect(
      growth[2].map(\.memory) == [
        MemoryGrowth(from: 1_000 * Self.megabyte, to: 5_000 * Self.megabyte, since: epoch)
      ])
  }

  @Test func `an overload is known from the look that finds it, with the programs behind it`() async
  {
    let samples = await looks(9)

    // The first look has nothing to compare with. From the second on a minute has to pass.
    #expect(samples.map { $0.overload != nil } == Array(repeating: false, count: 7) + [true, true])
    let overload = samples.last?.overload
    #expect(overload?.causes == [.cpu])
    #expect(overload?.beganAt == epoch.addingTimeInterval(10))
    // One of them runs in a Session, and one the system runs for an application.
    #expect(
      overload?.heaviest.map(\.program.name) == ["vitest", "Docker Desktop", "Claude Code"])
    #expect(overload?.heaviest.map { $0.usage.cpuPercent.rounded() } == [240, 110, 10])
  }

  @Test func `an overload lasts through a look at which the Mac tells nothing`() async {
    let samples = await looks(
      3,
      machine: { seconds in
        seconds == 20 ? nil : Self.counters(after: seconds, pressure: .critical)
      })

    #expect(samples.map { $0.overload?.causes } == [nil, [.memory], [.memory]])
  }
}
