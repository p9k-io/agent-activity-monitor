import AAMCore
import Foundation
import Testing

struct UsageTests {
  @Test func `CPU use is the CPU time spent divided by the time that passed`() {
    let before = Snapshot(takenAt: epoch, processes: [.make(1, cpu: .seconds(10))])
    let after = Snapshot(
      takenAt: epoch.addingTimeInterval(10), processes: [.make(1, cpu: .seconds(15))])

    let usage = Usage(previous: before, current: after)

    #expect(usage.cpuPercent(of: ProcessRecord.make(1).key) == 50)
  }

  @Test func `what finished children used is part of the CPU use of who collected them`() {
    let before = Snapshot(takenAt: epoch, processes: [.make(1, collected: .seconds(100))])
    let after = Snapshot(
      takenAt: epoch.addingTimeInterval(10),
      processes: [.make(1, cpu: .seconds(1), collected: .seconds(104))])

    let usage = Usage(previous: before, current: after)

    #expect(usage.cpuPercent(of: ProcessRecord.make(1).key) == 50)
  }

  @Test func `a process that started in between used all the CPU time it has`() {
    let started = ProcessRecord.make(1, cpu: .seconds(4), startedAfter: 5)
    let before = Snapshot(takenAt: epoch, processes: [])
    let after = Snapshot(takenAt: epoch.addingTimeInterval(10), processes: [started])

    #expect(Usage(previous: before, current: after).cpuPercent(of: started.key) == 40)
  }

  @Test func `an older process that was not seen before has no measured CPU use yet`() {
    let older = ProcessRecord.make(1, cpu: .seconds(15), startedAfter: -60)
    let before = Snapshot(takenAt: epoch, processes: [])
    let after = Snapshot(takenAt: epoch.addingTimeInterval(10), processes: [older])

    #expect(Usage(previous: before, current: after).cpuPercent(of: older.key) == 0)
  }

  @Test func `a recycled process identifier does not inherit the old process's CPU time`() {
    let before = Snapshot(takenAt: epoch, processes: [.make(1, cpu: .seconds(100))])
    let reborn = ProcessRecord.make(1, cpu: .seconds(1), startedAfter: 5)
    let after = Snapshot(takenAt: epoch.addingTimeInterval(10), processes: [reborn])

    #expect(Usage(previous: before, current: after).cpuPercent(of: reborn.key) == 10)
  }

  @Test func `snapshots taken at the same instant measure nothing`() {
    let before = Snapshot(takenAt: epoch, processes: [.make(1, cpu: .seconds(1))])
    let after = Snapshot(takenAt: epoch, processes: [.make(1, cpu: .seconds(2))])

    #expect(Usage(previous: before, current: after).cpuPercent(of: ProcessRecord.make(1).key) == 0)
  }
}

struct UsageCombiningTests {
  let own = ProcessRecord.make(1, user: 501)
  let other = ProcessRecord.make(2, user: 0)

  @Test func `a measurement can be limited to some processes`() {
    let before = Snapshot(takenAt: epoch, processes: [own, other])
    let after = Snapshot(
      takenAt: epoch.addingTimeInterval(10),
      processes: [.make(1, cpu: .seconds(5), user: 501), .make(2, cpu: .seconds(2), user: 0)])

    let usage = Usage(previous: before, current: after).limited { $0.pid == 1 }

    #expect(usage.cpuPercent(of: own.key) == 50)
    #expect(usage.cpuPercent(of: other.key) == 0)
  }

  @Test func `two measurements of different processes combine into one`() {
    let fast = Usage([own.key: 50])
    let slow = Usage([other.key: 20])

    let both = fast.merging(slow)

    #expect(both.cpuPercent(of: own.key) == 50)
    #expect(both.cpuPercent(of: other.key) == 20)
  }
}

struct CulpritTrackerTests {
  func culprit(_ id: String) -> LoadGroup {
    LoadGroup(
      id: id, title: id, kind: .program, project: nil, cpuPercent: 100, memoryBytes: 0,
      processes: [])
  }

  @Test func `a Culprit is hot since it was first seen and stays so while it lasts`() {
    var tracker = CulpritTracker()

    let first = tracker.track([culprit("a")], at: epoch)
    let later = tracker.track([culprit("a"), culprit("b")], at: epoch.addingTimeInterval(60))

    #expect(first.map(\.hotSince) == [epoch])
    #expect(later.map(\.hotSince) == [epoch, epoch.addingTimeInterval(60)])
  }

  @Test func `a Culprit that cooled down starts over when it comes back`() {
    var tracker = CulpritTracker()
    _ = tracker.track([culprit("a")], at: epoch)
    _ = tracker.track([], at: epoch.addingTimeInterval(60))

    let back = tracker.track([culprit("a")], at: epoch.addingTimeInterval(120))

    #expect(back.first?.hotSince == epoch.addingTimeInterval(120))
  }
}

struct CulpritRankerTests {
  /// Builds two snapshots ten seconds apart in which each process spent `seconds` of CPU time.
  func measure(
    _ spent: [(ProcessRecord, seconds: Int64)],
    sessions: [Session] = [],
    engines: [Engine] = []
  ) -> (Inventory, Usage) {
    let before = Snapshot(takenAt: epoch, processes: spent.map(\.0))
    let after = Snapshot(
      takenAt: epoch.addingTimeInterval(10),
      processes: spent.map { process, seconds in
        ProcessRecord(
          pid: process.pid,
          parentPID: process.parentPID,
          groupID: process.groupID,
          userID: process.userID,
          startedAt: process.startedAt,
          executablePath: process.executablePath,
          arguments: process.arguments,
          workingDirectory: process.workingDirectory,
          cpuTime: process.cpuTime + .seconds(seconds),
          residentBytes: process.residentBytes,
          isZombie: process.isZombie,
          hasTerminal: process.hasTerminal,
          markers: process.markers,
          footprintBytes: process.footprintBytes
        )
      }
    )
    return (
      Attributor().inventory(of: after, sessions: sessions, engines: engines),
      Usage(previous: before, current: after)
    )
  }

  @Test func `a Session is one Culprit with the load of its whole tree`() throws {
    let root = ProcessRecord.make(100, path: "/opt/bin/claude", rss: 1_000)
    let child = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node", rss: 2_000)
    let session = Session.make("s1", root: root, project: "/work/alpha", title: "Fix login")
    let (inventory, usage) = measure([(root, 1), (child, 4)], sessions: [session])

    let culprits = CulpritRanker(threshold: 25).culprits(in: inventory, usage: usage)

    let culprit = try #require(culprits.first)
    #expect(culprits.count == 1)
    #expect(culprit.title == "Fix login")
    #expect(culprit.kind == .session(session.id))
    #expect(culprit.project == Project(root: "/work/alpha"))
    #expect(culprit.cpuPercent == 50)
    #expect(culprit.memoryBytes == 3_000)
    #expect(culprit.processes.count == 2)
  }

  @Test func `a Session without a title is named after its Project`() throws {
    let root = ProcessRecord.make(100, path: "/opt/bin/claude")
    let session = Session.make("s1", root: root, project: "/work/alpha")
    let (inventory, usage) = measure([(root, 5)], sessions: [session])

    let culprit = try #require(CulpritRanker().culprits(in: inventory, usage: usage).first)

    #expect(culprit.title == "alpha")
  }

  @Test func `what stays under the threshold is not a Culprit`() {
    let quiet = ProcessRecord.make(7, path: "/usr/local/bin/quiet")
    let (inventory, usage) = measure([(quiet, 1)])

    #expect(CulpritRanker(threshold: 25).culprits(in: inventory, usage: usage).isEmpty)
  }

  @Test func `unattributed processes of one application are one Culprit`() throws {
    let renderer = ProcessRecord.make(
      30,
      path: "/Applications/Browser.app/Contents/Helpers/Browser Helper.app/Contents/MacOS/Helper")
    let gpu = ProcessRecord.make(31, path: "/Applications/Browser.app/Contents/MacOS/Browser")
    let (inventory, usage) = measure([(renderer, 2), (gpu, 2)])

    let culprits = CulpritRanker(threshold: 25).culprits(in: inventory, usage: usage)

    let culprit = try #require(culprits.first)
    #expect(culprits.count == 1)
    #expect(culprit.title == "Browser")
    #expect(culprit.project == nil)
    #expect(culprit.cpuPercent == 40)
  }

  @Test func `unattributed processes outside an application are grouped by name`() throws {
    let first = ProcessRecord.make(40, path: "/usr/libexec/indexer")
    let second = ProcessRecord.make(41, path: "/usr/libexec/indexer")
    let (inventory, usage) = measure([(first, 2), (second, 2)])

    let culprit = try #require(CulpritRanker().culprits(in: inventory, usage: usage).first)

    #expect(culprit.title == "indexer")
    #expect(culprit.processes.count == 2)
  }

  @Test func `a Culprit's memory is what its processes hold together, not their resident pages`()
    throws
  {
    let first = ProcessRecord.make(40, path: "/usr/libexec/indexer", rss: 900, footprint: 300)
    let second = ProcessRecord.make(41, path: "/usr/libexec/indexer", rss: 600, footprint: 50)
    // The system runs one too. Of that one only the resident memory is known.
    let system = ProcessRecord.make(42, path: "/usr/libexec/indexer", rss: 80, user: 0)
    let (inventory, usage) = measure([(first, 2), (second, 2), (system, 2)])

    let culprit = try #require(CulpritRanker().culprits(in: inventory, usage: usage).first)

    #expect(culprit.memoryBytes == 430)
  }

  @Test func `induced load is one Culprit under its own name`() throws {
    let first = ProcessRecord.make(50, path: "/usr/libexec/renderer")
    let second = ProcessRecord.make(51, path: "/usr/libexec/renderer")
    let unrelated = ProcessRecord.make(52, path: "/usr/libexec/renderer")
    let (inventory, usage) = measure([(first, 3), (second, 3), (unrelated, 4)])
    let load = InducedLoad(
      id: "web:example", kind: .webContent(application: "example"),
      title: "Web content of Example",
      program: Program(name: "Example", part: "page", recordedName: "Example"),
      processes: [first.key, second.key])

    let culprits = CulpritRanker().culprits(in: inventory, usage: usage, inducedLoad: [load])

    #expect(culprits.map(\.title) == ["Web content of Example", "renderer"])
    #expect(culprits.map(\.kind) == [.pages(application: "example"), .program])
    #expect(culprits.first?.cpuPercent == 60)
    #expect(culprits.first?.processes.count == 2)
  }

  @Test func `a process that belongs to a Project but to no Session is a Culprit of the Project`()
    throws
  {
    let root = ProcessRecord.make(100, path: "/opt/bin/claude", terminal: true)
    let daemon = ProcessRecord.make(400, path: "/opt/bin/watcher", cwd: "/work/alpha")
    let session = Session.make("s1", root: root, project: "/work/alpha")
    let (inventory, usage) = measure([(root, 0), (daemon, 5)], sessions: [session])

    let culprit = try #require(CulpritRanker().culprits(in: inventory, usage: usage).first)

    #expect(culprit.title == "watcher")
    #expect(culprit.project == Project(root: "/work/alpha"))
  }

  @Test func `an engine is one Culprit of its own, without what it runs for a Session`() throws {
    let window = ProcessRecord.make(100, path: "/opt/bin/opencode", terminal: true)
    let service = ProcessRecord.make(200, parent: 100, path: "/opt/bin/opencode")
    let search = ProcessRecord.make(201, parent: 200, path: "/opt/bin/search-mcp")
    let tool = ProcessRecord.make(210, parent: 200, path: "/opt/bin/node")
    let byHand = ProcessRecord.make(300, path: "/opt/bin/opencode")
    let (inventory, usage) = measure(
      [(window, 1), (service, 3), (search, 3), (tool, 8), (byHand, 4)],
      sessions: [
        .make("ses_a", root: window, harness: .openCode, title: "Fix login"),
        .make(
          "ses_b", root: service, harness: .openCode, title: "Write tests", ownsRoot: false,
          branches: [tool], engines: [service]),
      ],
      engines: [
        Engine(root: service.key, harness: .openCode, comesBack: true),
        Engine(root: byHand.key, harness: .openCode, comesBack: false),
      ])

    let culprits = CulpritRanker(threshold: 5).culprits(in: inventory, usage: usage)

    #expect(
      culprits.map(\.title) == ["Write tests", "OpenCode service", "OpenCode server", "Fix login"])
    #expect(culprits.map(\.cpuPercent) == [80, 60, 40, 10])
    #expect(culprits[1].kind == .engine(.openCode))
    #expect(culprits[1].project == nil)
    #expect(culprits[1].processes == [service.key, search.key])
    #expect(Set(culprits.map(\.id)).count == 4)
    // A Session can be ended as long as it has a window.
    #expect(culprits.map(\.cleanupCommand) == [nil, nil, nil, "End Session…"])
  }

  @Test func `Culprits are listed from the heaviest`() {
    let light = ProcessRecord.make(1, path: "/usr/local/bin/light")
    let heavy = ProcessRecord.make(2, path: "/usr/local/bin/heavy")
    let (inventory, usage) = measure([(light, 3), (heavy, 9)])

    let titles = CulpritRanker().culprits(in: inventory, usage: usage).map(\.title)

    #expect(titles == ["heavy", "light"])
  }
}
