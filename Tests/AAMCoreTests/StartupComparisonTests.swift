import AAMCore
import Foundation
import Testing

struct StartupComparisonTests {
  let base = Date(timeIntervalSinceReferenceDate: 6000)

  @Test func `the timing disclosure counts changes in the singular and plural`() throws {
    let prior = snapshot(0, [.init(domain: .person, label: "Index", startedAt: base + 31)])
    let none = snapshot(600, [])
    let one = snapshot(600, [.init(domain: .person, label: "Index", startedAt: base + 632)])
    #expect(
      try #require(none.changes(since: prior)).timingTitle
        == "Start offsets and loading times (0 changes)")
    #expect(
      try #require(one.changes(since: prior)).timingTitle
        == "Start offsets and loading times (1 change)")
  }

  @Test func `one package installation shared by two helpers counts once`() throws {
    let prior = snapshot(
      0, [.init(domain: .person, label: "Sync", bundleID: "example.old", version: "1")])
    let current = snapshot(
      600,
      [
        .init(
          domain: .person, label: "Sync", bundleID: "example.new", version: "2",
          receiptDate: base + 300),
        .init(
          domain: .person, label: "Helper", bundleID: "example.new", version: "2",
          receiptDate: base + 300),
        .init(domain: .person, label: "Future", receiptDate: base + 800),
      ])
    let changes = try #require(current.changes(since: prior))
    #expect(changes.installations.count == 1)
    #expect(changes.versions.isEmpty)
  }

  @Test func `registration is independent of files and of the other domain`() throws {
    let prior = snapshot(
      0,
      [
        .init(domain: .person, label: "Sync", registered: true),
        .init(domain: .system, label: "Index", registered: true),
      ], missing: [.propertyList])
    let current = snapshot(
      600,
      [
        .init(domain: .person, label: "Sync", registered: false),
        .init(domain: .person, label: "New", registered: true),
      ], missing: [.propertyList, .serviceManagement])
    let changes = try #require(current.changes(since: prior))
    #expect(changes.gone.map(\.label) == ["Sync"])
    #expect(changes.added.map(\.label) == ["New"])
    #expect(changes.installations.isEmpty)
    #expect(changes.comparedDomains == [.person])
    #expect(changes.registrationNote.contains("User job list"))
    #expect(changes.registrationNote.contains("system registrations unknown"))
    #expect(changes.overviewText.contains("1 new"))
    #expect(changes.overviewText.contains("1 gone"))
  }

  @Test func `an invalid end and a missing start cannot measure loading`() throws {
    let prior = snapshot(
      0, [.init(domain: .person, label: "Sync", startedAt: base + 34, readyAt: base + 36)])
    let current = snapshot(
      600, [.init(domain: .person, label: "Sync", startedAt: base + 641, readyAt: base + 640)])
    let changes = try #require(current.changes(since: prior))
    #expect(changes.timings.first?.launchOffsetDelta == 7)
    #expect(changes.timings.first?.durationDelta == nil)
    let unknown = snapshot(600, [.init(domain: .person, label: "Sync", readyAt: base + 650)])
    #expect(try #require(unknown.changes(since: prior)).timings.isEmpty)
  }

  @Test func `only the first few minutes after the load window are timely`() {
    #expect(!StartupSummary.isTimely(login: base, now: base + 299))
    #expect(StartupSummary.isTimely(login: base, now: base + 320))
    #expect(!StartupSummary.isTimely(login: base, now: base + 3600))
  }

  func snapshot(
    _ offset: Double, _ items: [StartupSnapshot.Item],
    missing: Set<LaunchInventory.Source> = []
  ) -> StartupSnapshot {
    StartupSnapshot(
      boot: base + offset, login: base + offset + 30, readAt: base + offset + 90,
      items: items, unavailableSources: missing)
  }

  @Test func `the first inventory and another reading of the same boot have no baseline`() {
    let first = snapshot(0, [.init(domain: .person, label: "Index")])
    #expect(first.changes(since: nil) == nil)
    #expect(first.changes(since: snapshot(0, [])) == nil)
  }

  @Test func `the same label in two domains identifies two background items`() throws {
    let prior = snapshot(0, [.init(domain: .system, label: "Sync")])
    let current = snapshot(600, [.init(domain: .person, label: "Sync")])
    let changes = try #require(current.changes(since: prior))
    #expect(changes.added.map(\.label) == ["Sync"])
    #expect(changes.added.first?.domain == .person)
    #expect(changes.gone.map(\.label) == ["Sync"])
    #expect(changes.gone.first?.domain == .system)
    #expect(changes.installations.isEmpty)
  }

  @Test(arguments: [LaunchInventory.Source.userJobList, .propertyList])
  func `missing coverage cannot establish absence in either direction`(
    _ source: LaunchInventory.Source
  ) throws {
    let items = [StartupSnapshot.Item(domain: .person, label: "Index")]
    let partial = snapshot(600, [], missing: [source])
    let lost = try #require(partial.changes(since: snapshot(0, items)))
    let restored = try #require(snapshot(1200, items).changes(since: partial))
    #expect(lost.gone.isEmpty)
    #expect(restored.added.isEmpty)
  }

  @Test func `two versions and a dated installation receipt are independent evidence`() throws {
    let prior = snapshot(
      0,
      [
        .init(domain: .person, label: "Index", version: "1.2"),
        .init(domain: .person, label: "Sync"),
      ])
    let current = snapshot(
      600,
      [
        .init(domain: .person, label: "Sync", version: "3"),
        .init(domain: .person, label: "Index", version: "1.3"),
        .init(domain: .system, label: "Archive", receiptDate: base + 300),
        .init(domain: .system, label: "Export", receiptDate: base + 60),
      ])
    let changes = try #require(current.changes(since: prior))
    #expect(changes.versions.map(\.label) == ["Index"])
    #expect(changes.versions.first?.before == "1.2")
    #expect(changes.versions.first?.after == "1.3")
    #expect(changes.installations.map(\.label) == ["Archive"])
  }

  @Test func `a later start can still take less time and a missing end stays unknown`() throws {
    let prior = snapshot(
      0,
      [
        .init(domain: .person, label: "Index", startedAt: base + 32, readyAt: base + 40),
        .init(domain: .person, label: "Sync", startedAt: base + 35),
      ])
    let current = snapshot(
      600,
      [
        .init(domain: .person, label: "Index", startedAt: base + 642, readyAt: base + 645),
        .init(domain: .person, label: "Sync", startedAt: base + 650, readyAt: base + 660),
      ])
    let changes = try #require(current.changes(since: prior))
    let index = try #require(changes.timings.first { $0.label == "Index" })
    #expect(index.launchOffsetDelta == 10)
    #expect(index.durationDelta == -5)
    let sync = try #require(changes.timings.first { $0.label == "Sync" })
    #expect(sync.launchOffsetDelta == 15)
    #expect(sync.durationDelta == nil)
    #expect(sync.description.contains("15 s later"))
    #expect(sync.description.contains("loading time unknown"))
    #expect(index.description.contains("5 s shorter"))
    #expect(changes.timingTitle == "Start offsets and loading times (2 changes)")
  }

  @Test func `Overview keeps gaps and links the largest recorded CPU time to Startup`() throws {
    let login = base + 630
    let timeline = StartupTimeline(
      boot: base + 600, consoleLogin: login, userID: 501, processes: [])
    let minute = MachineMinute(
      start: base + 720, cpuPercent: 40, peakCPUPercent: 60, memoryUsed: 20,
      swapUsed: 0, pressure: .normal, bytesRead: 1, bytesWritten: 2)
    let load = StartupLoad(
      login: login, until: login + 300, minutes: [minute],
      programsByMinute: [
        minute.start: [
          ProgramTotal(
            program: "Sync", cpuSeconds: 1, peakMemoryBytes: 0, bytesRead: 0, bytesWritten: 0),
          ProgramTotal(
            program: "Index", cpuSeconds: 8, peakMemoryBytes: 0, bytesRead: 0, bytesWritten: 0),
        ]
      ])
    let current = snapshot(600, [.init(domain: .person, label: "Index")])
    let changes = try #require(current.changes(since: snapshot(0, [])))
    let summary = try #require(
      StartupSummary(timeline: timeline, load: load, changes: changes))
    #expect(summary.beforeLogin == "30 s")
    #expect(summary.recordedRanges == "90–150 s")
    #expect(summary.missingRanges == "0–90, 150–300 s")
    #expect(summary.changes?.added.map(\.label) == ["Index"])
    #expect(summary.nextStep?.evidence.program == "Index")
    #expect(summary.destination == .startup)
    #expect(summary.linkTitle == "Show What to Check")
    let empty = StartupLoad(login: login, until: login, minutes: [])
    let fallback = try #require(StartupSummary(timeline: timeline, load: empty, changes: nil))
    #expect(fallback.linkTitle == "Review Startup")
    #expect(summary.notificationText.contains("90–150 s"))
    #expect(!summary.notificationText.contains("Index"))
    let unknown = StartupTimeline(boot: base, consoleLogin: nil, userID: 501, processes: [])
    #expect(StartupSummary(timeline: unknown, load: load, changes: nil) == nil)
  }
}
