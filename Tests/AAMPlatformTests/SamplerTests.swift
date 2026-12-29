import AAMCore
import AAMPlatform
import Foundation
import Testing

struct SamplerTests {
  let scratch: TemporaryDirectory

  init() throws {
    scratch = try TemporaryDirectory()
  }

  /// A process with the given CPU time. The current user is 501 in these fixtures.
  func process(
    _ pid: Int32, parent: Int32 = 1, path: String = "/opt/bin/worker", cpu seconds: Int64,
    collected: Int64 = 0, user: UInt32 = 501
  ) -> ProcessRecord {
    ProcessRecord(
      pid: pid, parentPID: parent, groupID: pid, userID: user, startedAt: epoch,
      executablePath: path, arguments: [], workingDirectory: "/work/alpha",
      cpuTime: .seconds(seconds), residentBytes: 100, isZombie: false, hasTerminal: false,
      markers: [:], collectedCPUTime: .seconds(collected))
  }

  func snapshot(after seconds: TimeInterval, _ processes: ProcessRecord...) -> Snapshot {
    Snapshot(takenAt: epoch.addingTimeInterval(seconds), processes: processes)
  }

  func sampler(
    _ snapshots: [Snapshot], adapter: ClaudeLike = ClaudeLike(), store: Store? = nil,
    refreshOthersEvery: Int = 6
  ) -> (Sampler, ScriptedSource) {
    let source = ScriptedSource(snapshots)
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [adapter]), store: store,
      ownUser: 501, refreshOthersEvery: refreshOthersEvery)
    return (sampler, source)
  }

  @Test func `the first sample measures nothing and the second measures the time between them`()
    async
  {
    let (sampler, _) = sampler([
      snapshot(after: 0, process(1, cpu: 0)),
      snapshot(after: 10, process(1, cpu: 5)),
    ])

    let first = await sampler.tick()
    let second = await sampler.tick()

    #expect(first.culprits.isEmpty)
    #expect(second.culprits.map(\.culprit.title) == ["worker"])
    #expect(second.culprits.first?.culprit.cpuPercent == 50)
  }

  @Test func `other users' processes are measured between the looks that refresh them`() async {
    let own = process(1, cpu: 0)
    let (sampler, source) = sampler(
      [
        snapshot(after: 0, own, process(2, path: "/usr/libexec/indexer", cpu: 0, user: 0)),
        snapshot(after: 5, own, process(2, path: "/usr/libexec/indexer", cpu: 0, user: 0)),
        snapshot(after: 10, own, process(2, path: "/usr/libexec/indexer", cpu: 0, user: 0)),
        snapshot(after: 15, own, process(2, path: "/usr/libexec/indexer", cpu: 15, user: 0)),
        snapshot(after: 20, own, process(2, path: "/usr/libexec/indexer", cpu: 15, user: 0)),
      ], refreshOthersEvery: 3)

    var samples: [Sample] = []
    for _ in 0..<5 {
      samples.append(await sampler.tick())
    }

    // Fifteen seconds of CPU over the fifteen seconds between the two refreshes, not over
    // the five seconds since the look before.
    #expect(samples[3].culprits.first?.culprit.cpuPercent == 100)
    #expect(samples[4].culprits.first?.culprit.cpuPercent == 100)
    #expect(source.refreshes == [true, false, false, true, false])
  }

  /// `ps` fails now and then, and on a Mac with a lot to do it may not finish in time.
  @Test func `what could not be read about other users' processes is not taken for their use`()
    async
  {
    func look(_ seconds: TimeInterval, cpu: Int64, isRead: Bool = true) -> Snapshot {
      Snapshot(
        takenAt: epoch.addingTimeInterval(seconds),
        processes: [process(2, path: "/usr/libexec/indexer", cpu: cpu, user: 0)],
        hasReadOtherUsers: isRead)
    }
    let (sampler, _) = sampler(
      [
        look(0, cpu: 0, isRead: false), look(10, cpu: 900), look(20, cpu: 905),
        look(30, cpu: 905, isRead: false), look(40, cpu: 921),
      ], refreshOthersEvery: 1)

    var use: [Double] = []
    for _ in 0..<5 {
      use.append(await sampler.tick().usage.cpuPercent(of: process(2, cpu: 0).key))
    }

    // Nothing to compare the first reading with, then five seconds in ten, and at last sixteen
    // seconds in the twenty since anything was known.
    #expect(use == [0, 0, 50, 50, 80])
  }

  @Test func `a child that ended is still known when its parent collects it a look later`() async {
    let shell = process(10, cpu: 0)
    let (sampler, _) = sampler([
      snapshot(after: 0, shell, process(20, parent: 10, cpu: 3600)), snapshot(after: 10, shell),
      snapshot(after: 20, process(10, cpu: 0, collected: 3604)),
    ])

    var samples: [Sample] = []
    for _ in 0..<3 {
      samples.append(await sampler.tick())
    }

    #expect(samples.map { $0.usage.cpuPercent(of: shell.key) } == [0, 0, 40])
  }

  @Test func `a Culprit is what uses as much as a person chose, from the first look on`() async {
    // It uses half a core all the time.
    let source = ScriptedSource(
      (0...3).map { look in
        snapshot(after: Double(look) * 10, process(1, cpu: Int64(look) * 5))
      })
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []), store: nil,
      settings: Sampler.Settings(culpritThreshold: 60), ownUser: 501)

    _ = await sampler.tick()
    #expect(await sampler.tick().culprits.isEmpty)
    await sampler.update(Sampler.Settings(culpritThreshold: 40))
    #expect(await sampler.tick().culprits.map(\.culprit.cpuPercent) == [50])
    await sampler.update(Sampler.Settings(culpritThreshold: 60))
    #expect(await sampler.tick().culprits.isEmpty)
  }

  @Test func `a Culprit keeps the time it became one`() async {
    let (sampler, _) = sampler([
      snapshot(after: 0, process(1, cpu: 0)),
      snapshot(after: 10, process(1, cpu: 10)),
      snapshot(after: 20, process(1, cpu: 20)),
    ])

    _ = await sampler.tick()
    _ = await sampler.tick()
    let third = await sampler.tick()

    #expect(third.culprits.first?.hotSince == epoch.addingTimeInterval(10))
  }

  @Test func `what is remembered reaches the store`() async throws {
    let url = scratch.url.appendingPathComponent("aam.sqlite")
    let claude = process(100, path: "/opt/bin/claude", cpu: 0)
    let (sampler, _) = sampler([snapshot(after: 0, claude)], store: try Store(url: url))

    _ = await sampler.tick()

    #expect(try Store(url: url).loadMemory().sessions.count == 1)
  }

  @Test func `the CPU time a Session used reaches the store`() async throws {
    let url = scratch.url.appendingPathComponent("aam.sqlite")
    let (sampler, _) = sampler(
      [
        snapshot(after: 0, process(100, path: "/opt/bin/claude", cpu: 0)),
        snapshot(after: 10, process(100, path: "/opt/bin/claude", cpu: 4)),
      ], store: try Store(url: url))

    _ = await sampler.tick()
    _ = await sampler.tick()
    await sampler.flush()

    let totals = try Store(url: url).usageTotals(since: epoch)
    #expect(totals.map(\.kind) == [.harness])
    #expect(totals.map(\.cpuSeconds) == [4])
    #expect(totals.map(\.session) == [SessionID(harness: .claudeCode, value: "s-100")])
  }

  @Test func `the hours the Mac slept are not taken for hours of work`() async throws {
    let url = scratch.url.appendingPathComponent("aam.sqlite")
    let night: TimeInterval = 8 * 3600
    let (sampler, _) = sampler(
      [
        Snapshot(
          takenAt: epoch, processes: [process(100, path: "/opt/bin/claude", cpu: 0)],
          awake: .seconds(500)),
        Snapshot(
          takenAt: epoch.addingTimeInterval(night + 10),
          processes: [process(100, path: "/opt/bin/claude", cpu: 4)], awake: .seconds(510)),
      ], store: try Store(url: url))

    _ = await sampler.tick()
    let morning = await sampler.tick()
    await sampler.flush()

    #expect(morning.culprits.map(\.culprit.cpuPercent) == [40])
    #expect(try Store(url: url).usageTotals(since: epoch).map(\.cpuSeconds) == [4])
  }

  @Test func `history adds up to what the looks measured over fifteen minutes`() async throws {
    let url = scratch.url.appendingPathComponent("aam.sqlite")
    // Ninety looks ten seconds apart. The Session's root uses a different amount each time.
    var spent: Int64 = 0
    var snapshots: [Snapshot] = []
    for look in 0...90 {
      spent += Int64(1 + look % 7)
      snapshots.append(
        snapshot(after: Double(look) * 10, process(100, path: "/opt/bin/claude", cpu: spent)))
    }
    let measured = Double(spent - 1)
    let (sampler, _) = sampler(snapshots, store: try Store(url: url))

    for _ in snapshots {
      _ = await sampler.tick()
    }
    await sampler.flush()

    let report = try Store(url: url).usageReport(since: epoch)
    #expect(abs(report.cpuSeconds - measured) < 0.001)
    #expect(report.rows.count == 1)
  }

  @Test func `without a store, history does not pile up in memory`() async {
    let (sampler, _) = sampler([
      snapshot(after: 0, process(100, path: "/opt/bin/claude", cpu: 0)),
      snapshot(after: 10, process(100, path: "/opt/bin/claude", cpu: 4)),
      snapshot(after: 80, process(100, path: "/opt/bin/claude", cpu: 30)),
    ])

    for _ in 0..<3 {
      _ = await sampler.tick()
    }

    #expect(await sampler.historyBacklog == 0)
  }

  @Test func `changing the thresholds changes what is Stale`() async {
    let claude = process(100, path: "/opt/bin/claude", cpu: 0)
    let adapter = ClaudeLike(state: .idle, lastActivityAt: epoch.addingTimeInterval(-7200))
    let (sampler, _) = sampler([snapshot(after: 0, claude)], adapter: adapter)

    let lenient = await sampler.tick()
    await sampler.update(
      Sampler.Settings(thresholds: StaleThresholds(idleSession: .seconds(3600))))
    let strict = await sampler.tick()

    #expect(lenient.findings.isEmpty)
    #expect(strict.findings.map(\.kind) == [.idleSession])
  }

  // MARK: Sessions of earlier looks

  /// The Project a daemon in this directory is put in at the last look, after looks that found a
  /// Session working in each of these directories in turn, and then nobody.
  func project(of directory: String, afterWorkIn places: [String]) async -> Project? {
    let sessions = places.map { ProcessRecord.make(100, path: "/opt/bin/claude", cwd: $0) }
    let daemon = ProcessRecord.make(200, path: "/opt/bin/watcher", cwd: directory, terminal: false)
    let looks = [[]] + sessions.map { [$0] } + [[], [daemon]]
    let source = ScriptedSource(
      looks.enumerated().map { number, processes in
        Snapshot(takenAt: epoch.addingTimeInterval(Double(number) * 10), processes: processes)
      })
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]), store: nil,
      ownUser: 501)
    for _ in looks.dropLast() {
      _ = await sampler.tick()
    }
    return await sampler.tick().observation.inventory.projects.first?.project
  }

  @Test func `a daemon belongs to the Project of a Session that came and went since the start`()
    async
  {
    let known = await project(of: "/work/alpha/web", afterWorkIn: ["/work/alpha"])
    let unknown = await project(of: "/work/beta/web", afterWorkIn: ["/work/alpha"])

    #expect(known == Project(root: "/work/alpha"))
    #expect(unknown == nil)
  }

  @Test func `a Session that went on in another Project is looked for only there`() async {
    let now = await project(of: "/work/beta/web", afterWorkIn: ["/work/alpha", "/work/beta"])
    let before = await project(of: "/work/alpha/web", afterWorkIn: ["/work/alpha", "/work/beta"])

    #expect(now == Project(root: "/work/beta"))
    #expect(before == nil)
  }

  @Test func `looks that find the same Session, or that it ended, need no other index`() async {
    let claude = process(100, path: "/opt/bin/claude", cpu: 0)
    let (sampler, _) = sampler([
      snapshot(after: 0, claude), snapshot(after: 10, claude), snapshot(after: 20),
    ])

    let first = await sampler.tick().memory
    let second = await sampler.tick().memory
    let third = await sampler.tick().memory

    // It was seen again, and then it was gone.
    #expect(first.sessions != second.sessions)
    #expect(second.sessions != third.sessions)
    #expect(first.sessionsRevision == second.sessionsRevision)
    #expect(second.sessionsRevision == third.sessionsRevision)
  }

  // MARK: The whole Mac

  /// What a made-up Mac with four cores has counted after so many seconds. It reads 1,000 bytes
  /// a second and works at a quarter of its power, unless a test gives other busy ticks.
  func counters(
    after seconds: TimeInterval, awake: TimeInterval? = nil, busy: UInt64? = nil
  ) -> MachineCounters {
    let awake = awake ?? seconds
    return MachineCounters(
      takenAt: epoch.addingTimeInterval(seconds), startedAt: epoch.addingTimeInterval(-3600),
      awake: .seconds(awake), cores: 4, busyTicks: busy ?? UInt64(awake * 100),
      totalTicks: UInt64(awake * 400), disk: DiskBytes(read: UInt64(awake * 1_000), written: 0),
      memory: MachineMemory(physical: 8, used: 4, swapUsed: 0, freed: nil, pressure: .normal))
  }

  /// Every look at a Mac without processes that has these counters to give, one for each time.
  func looks(_ readings: [(after: TimeInterval, counters: MachineCounters?)]) async -> [Sample] {
    let source = ScriptedSource(readings.map { snapshot(after: $0.after) })
    let machine = ScriptedMachine(readings.map(\.counters))
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: []), machine: machine,
      store: nil)
    var samples: [Sample] = []
    for _ in readings {
      samples.append(await sampler.tick())
    }
    #expect(machine.timesAsked == readings.count)
    return samples
  }

  @Test func `from the second look on, the whole Mac has the load since the look before`() async {
    let samples = await looks([
      (0, counters(after: 0)), (10, counters(after: 10, busy: 1_000)),
      (20, counters(after: 20, busy: 4_000)),
    ])

    #expect(samples[0].machine == nil)
    #expect(samples[0].recent.isEmpty)
    // Four cores have 4,000 ticks in ten seconds.
    #expect(samples[1].machine?.cpuPercent == 25)
    #expect(samples[2].machine?.cpuPercent == 75)
    #expect(samples[2].recent == [samples[1].machine, samples[2].machine])
  }

  @Test func `ten minutes of load are kept by the clock, whatever the time between looks`() async {
    // A look every ten seconds for ten minutes, then every three seconds for half a minute.
    let times =
      Array(stride(from: 0.0, through: 600, by: 10)) + stride(from: 603, through: 630, by: 3)

    let samples = await looks(times.map { ($0, counters(after: $0)) })

    // After ten minutes nothing had to go yet: every look but the first one has a load.
    #expect(samples[60].recent.count == 60)
    // Half a minute later the loads of the first thirty seconds are gone. Left are 57 of the
    // slow looks, from second 40 to second 600, and all ten of the fast ones.
    let kept = samples[70].recent.map { $0.takenAt.timeIntervalSince(epoch) }
    #expect(kept.count == 67)
    #expect(kept.first == 40)
    #expect(kept.last == 630)
    #expect(kept == kept.sorted())
  }

  @Test func `after a night asleep only the load since waking up is left`() async {
    let morning: TimeInterval = 8 * 3600

    let samples = await looks([
      (0, counters(after: 0)), (10, counters(after: 10)), (20, counters(after: 20)),
      (morning, counters(after: morning, awake: 25)),
    ])

    #expect(samples[2].recent.count == 2)
    #expect(samples[3].recent.map(\.takenAt) == [epoch.addingTimeInterval(morning)])
    #expect(samples[3].machine?.cpuPercent == 25)
    #expect(samples[3].machine?.readPerSecond == 1_000)
  }

  @Test func `a look at which the Mac tells nothing has no load, and the next one makes up for it`()
    async
  {
    let samples = await looks([
      (0, counters(after: 0)), (10, nil), (20, counters(after: 20)), (640, nil),
    ])

    #expect(samples[1].machine == nil)
    #expect(samples[1].recent.isEmpty)
    // Twice as long as between two looks, so nothing that was counted meanwhile is lost.
    #expect(samples[2].machine?.readPerSecond == 1_000)
    // What is too old goes all the same.
    #expect(samples[3].recent.isEmpty)
  }

  @Test func `a clock that was set back leaves no load in the future`() async {
    let samples = await looks([
      (300, counters(after: 300)), (310, counters(after: 310)),
      (100, counters(after: 100, awake: 320)),
    ])

    #expect(samples[2].recent.map(\.takenAt) == [epoch.addingTimeInterval(100)])
  }
}
