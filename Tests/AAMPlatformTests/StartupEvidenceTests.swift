import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct StartupEvidenceTests {
  @Test func `the sampler prunes small login records and only two inventories survive`() throws {
    let f = try StoreStartupTests()
    for minute in [0.0, 10, 20] {
      let timeline = f.timeline(minute - 1, minute)
      try f.store.recordStartup(timeline)
      try f.store.captureStartup(timeline) {
        StartupSnapshot(
          boot: f.fixture.at(minute - 1), login: f.fixture.at(minute),
          readAt: f.fixture.at(minute + 1),
          items: [.init(domain: .person, label: "example.sync", registered: true)])
      }
    }
    func count() throws -> Int {
      try f.store.reading { db in
        let logins = try #require(try f.store.meta("startup_logins", in: db))
        #expect(!logins.contains("example.sync"))
        return try db.rows("SELECT key FROM meta WHERE key GLOB 'startup_items_*'") {
          $0.text(0)
        }.count
      }
    }
    #expect(try count() == 2)
    try f.store.prune(before: f.fixture.at(11))
    #expect(try count() == 1)
  }

  @Test func `a boot needs only registrations and one local bundle read for two helpers`() throws {
    let disk = try TemporaryDirectory()
    try disk.file(
      "Library/LaunchAgents/unused.plist",
      "<plist><dict><key>Label</key><string>unused</string></dict></plist>")
    let items = LaunchdItems(
      root: disk.url, home: disk.url, user: "example", tool: LaunchdItems.list,
      systemJobs: { nil })
    let processes: [ProcessRecord] = [11, 12].map { pid in
      .make(
        pid, path: "/Applications/Example.app/Contents/Helpers/Sync", startedAfter: -5,
        terminal: false)
    }
    let inventory = items.inventory(
      readAt: epoch, listing: "PID\tStatus\tLabel\n11\t0\texample.sync\n12\t0\texample.helper\n",
      processes: processes.map(\.key), registrationsOnly: true)
    #expect(inventory.rows.map(\.label) == ["example.helper", "example.sync"])
    #expect(inventory.unavailableSources == [.propertyList, .serviceManagement])
    let data = try PropertyListSerialization.data(
      fromPropertyList: ["CFBundleIdentifier": "example.app", "CFBundleShortVersionString": "1.3"],
      format: .binary, options: 0)
    var reads = 0
    let bundles = StartupEvidence.bundles(
      in: Snapshot(takenAt: epoch, processes: processes), for: inventory
    ) { url in
      #expect(url.path == "/Applications/Example.app/Contents/Info.plist")
      reads += 1
      return data
    }
    #expect(reads == 1)
    #expect(bundles[11]?.version == "1.3")
    #expect(bundles[12]?.identifier == "example.app")
  }

  @Test func `versions refer to the same bundle and never contain paths`() {
    let inventory = LaunchInventory(
      readAt: epoch + 10, person: .init(labelByPID: [12: "example.sync"]),
      system: .init(), files: [], keys: [.init(pid: 12, startedAt: epoch + 1)],
      incompleteFiles: false)
    let snapshot = StartupEvidence.snapshot(
      boot: epoch - 60, login: epoch, inventory: inventory,
      bundles: [12: .init(start: epoch + 1, identifier: "other.bundle", version: "/example/path")],
      receipts: ["example.sync": epoch])
    #expect(snapshot.items.first?.version == nil)
    #expect(snapshot.items.first?.receiptDate == nil)
  }

  @Test func `the first observation survives reopening and a later login cannot replace it`() throws
  {
    let f = try StoreStartupTests()
    let first = f.timeline(-1, 0)
    let second = f.timeline(9, 10)
    let later = f.timeline(9, 15)
    try f.store.recordStartup(first)
    try f.store.captureStartup(first) {
      StartupSnapshot(
        boot: f.fixture.at(-1), login: epoch, readAt: epoch + 10,
        items: [.init(domain: .person, label: "example.sync", registered: true, version: "1")])
    }
    let reopened = try Store(url: f.fixture.url)
    try reopened.captureStartup(first) {
      Issue.record("A restart must not read the inventory again")
      return nil
    }
    try reopened.recordStartup(second)
    try reopened.captureStartup(second) {
      StartupSnapshot(
        boot: f.fixture.at(9), login: f.fixture.at(10), readAt: f.fixture.at(11),
        items: [
          .init(
            domain: .person, label: "example.sync", registered: true, version: "2",
            receiptDate: f.fixture.at(5))
        ], unavailableSources: [.propertyList])
    }
    try reopened.recordStartup(later)
    try reopened.captureStartup(later) {
      Issue.record("A second login must not replace the first observation")
      return nil
    }
    let report = try f.store.startupReport(for: second, at: f.fixture.at(16))
    let changes = try #require(report?.changes)
    #expect(changes.versions.first?.before == "1")
    #expect(changes.versions.first?.after == "2")
    #expect(changes.installations.map(\.label) == ["example.sync"])
    #expect(try reopened.startupReport(for: later, at: f.fixture.at(16))?.changes == nil)
    try reopened.prune(before: f.fixture.at(1))
    #expect(try reopened.startupReport(for: second, at: f.fixture.at(16))?.changes == nil)
  }

  @Test func `only safe identifiers and matched bundle evidence survive encoding`() throws {
    let inventory = LaunchInventory(
      readAt: epoch + 60,
      person: .init(
        labelByPID: [12: "example.sync"],
        lastExit: [
          "/private/example": 0, "job --option": 0, "example.unknown": 0,
          "example.job.11111111-2222-3333-4444-555555555555": 0, "example.worker.123456": 0,
        ]), system: nil, files: nil, keys: [.init(pid: 12, startedAt: epoch + 2)],
      incompleteFiles: true)
    let snapshot = StartupEvidence.snapshot(
      boot: epoch - 60, login: epoch, inventory: inventory,
      bundles: [12: .init(start: epoch + 2, identifier: "example.sync", version: "2.4")],
      receipts: ["example.sync": epoch - 10, "example.other": epoch])
    let item = try #require(snapshot.items.first { $0.label == "example.sync" })
    #expect(item.version == "2.4")
    #expect(item.receiptDate == epoch - 10)
    #expect(item.readyAt == nil)
    #expect(item.registered == true)
    #expect(snapshot.items.count == 2)
    #expect(snapshot.items.last?.version == nil)
    let encoded = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
    #expect(!encoded.contains("private"))
    #expect(!encoded.contains("option"))
    #expect(!encoded.contains("example.other"))
    let reused = StartupEvidence.snapshot(
      boot: epoch - 60, login: epoch, inventory: inventory,
      bundles: [12: .init(start: epoch + 3, identifier: "example.sync", version: "9")],
      receipts: [:])
    #expect(reused.items.allSatisfy { $0.version == nil })
  }

  @Test func `installation records require an exact package identifier and a date`() throws {
    let rows: [[String: Any]] = [
      ["date": epoch, "packageIdentifiers": ["example.sync"], "displayName": "Ignored"],
      ["date": epoch - 5, "packageIdentifiers": ["example.sync"]],
      ["packageIdentifiers": ["example.other"]],
    ]
    let data = try PropertyListSerialization.data(
      fromPropertyList: rows, format: .binary, options: 0)
    #expect(StartupEvidence.receipts(in: data) == ["example.sync": epoch])
    #expect(StartupEvidence.receipts(in: Data()).isEmpty)
  }
}
