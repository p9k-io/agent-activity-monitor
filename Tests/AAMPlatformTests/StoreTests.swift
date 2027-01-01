import AAMCore
import AAMPlatform
import Foundation
import SQLite3
import Testing

struct StoreTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("state/aam.sqlite")
  }

  /// Memory with one running Session, one ended Session and a remembered process.
  func sample() -> Memory {
    let running = SessionID(harness: .claudeCode, value: "running")
    let ended = SessionID(harness: .codex, value: "ended")
    let process = ProcessRecord.Key(pid: 4242, startedAt: epoch.addingTimeInterval(1.234567))
    var memory = Memory.empty
    memory.sessions[running] = Memory.PastSession(
      project: Project(root: "/work/alpha"), title: "Fix login", markers: ["ID": ["running"]],
      lastSeenAt: epoch.addingTimeInterval(60), endedAt: nil)
    memory.sessions[ended] = Memory.PastSession(
      project: Project(root: "/work/beta"), title: nil, markers: [:],
      lastSeenAt: epoch, endedAt: epoch.addingTimeInterval(30))
    memory.lineage[process] = Memory.Lineage(
      session: running, project: Project(root: "/work/alpha"))
    memory.activity[process] = Memory.Activity(
      lastBusyAt: epoch.addingTimeInterval(45.5), isExact: false)
    memory.activityAsOf = epoch.addingTimeInterval(60)
    return memory
  }

  // MARK: Where it is

  struct Place: Sendable {
    let chosen: String?
    let isDebugBuild: Bool
    let path: String
    let suite: String?
  }

  static let folders = "/Library/Application Support/io.p9k.agent-activity-monitor"
  static let places = [
    Place(chosen: nil, isDebugBuild: false, path: "\(folders)/aam.sqlite", suite: nil),
    Place(chosen: "", isDebugBuild: false, path: "\(folders)/aam.sqlite", suite: nil),
    Place(
      chosen: nil, isDebugBuild: true, path: "\(folders).debug/aam.sqlite",
      suite: "io.p9k.agent-activity-monitor.debug"),
    Place(
      chosen: "/scratch/aam.sqlite", isDebugBuild: false, path: "/scratch/aam.sqlite",
      suite: "io.p9k.agent-activity-monitor.scratch"),
    Place(
      chosen: "/scratch/aam.sqlite", isDebugBuild: true, path: "/scratch/aam.sqlite",
      suite: "io.p9k.agent-activity-monitor.scratch"),
  ]

  /// A newer version may give the store tables the installed app cannot write to, and what is
  /// switched on in a build somebody tries out must not be on in the app that looks after real work.
  @Test(arguments: places)
  func `a build somebody tries out has a store and settings of its own`(place: Place) {
    let environment = place.chosen.map { ["AAM_STORE": $0] } ?? [:]

    let url = Store.url(environment: environment, isDebugBuild: place.isDebugBuild)
    let suite = Store.settingsSuite(environment: environment, isDebugBuild: place.isDebugBuild)

    #expect(url.path.hasSuffix(place.path))
    #expect(suite == place.suite)
  }

  // MARK: What it remembers

  @Test func `a new store remembers nothing`() throws {
    #expect(try Store(url: url).loadMemory() == .empty)
  }

  @Test func `what is saved is loaded back unchanged`() throws {
    let store = try Store(url: url)

    try store.save(sample())

    #expect(try store.loadMemory() == sample())
  }

  @Test func `saving replaces what was remembered before`() throws {
    let store = try Store(url: url)
    try store.save(sample())
    var smaller = sample()
    smaller.lineage = [:]
    smaller.activity = [:]
    smaller.sessions.removeValue(forKey: SessionID(harness: .codex, value: "ended"))

    try store.save(smaller)

    #expect(try store.loadMemory() == smaller)
  }

  @Test func `what is known about activity can be left as it is`() throws {
    let store = try Store(url: url)
    try store.save(sample())
    var other = sample()
    other.sessions = [:]
    other.lineage = [:]
    other.activity = [:]
    other.activityAsOf = epoch.addingTimeInterval(90)

    try store.save(other, includingActivity: false)

    let kept = try store.loadMemory()
    #expect(kept.sessions.isEmpty)
    #expect(kept.lineage.isEmpty)
    #expect(kept.activity == sample().activity)
    #expect(kept.activityAsOf == sample().activityAsOf)
  }

  @Test func `a second connection to the same file sees what the first one saved`() throws {
    try Store(url: url).save(sample())

    #expect(try Store(url: url).loadMemory() == sample())
  }

  @Test func `the store file can be read by its owner only`() throws {
    _ = try Store(url: url)

    let permissions = try #require(
      FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)
    #expect(permissions.intValue & 0o077 == 0)
  }

  @Test func `a file that is not a database is refused`() throws {
    try scratch.file("state/aam.sqlite", "this is not a database, just some text\n")

    #expect(throws: StoreError.self) {
      try Store(url: url)
    }
  }

  // MARK: Cleanup requests

  func request(_ id: String, after seconds: TimeInterval = 0) -> CleanupRequest {
    CleanupRequest(
      id: id, createdAt: epoch.addingTimeInterval(seconds),
      requester: SessionID(harness: .claudeCode, value: "s1"), reason: "left over from my tests",
      targets: [ProcessRecord.Key(pid: 4242, startedAt: epoch.addingTimeInterval(1.234567))])
  }

  @Test func `a Cleanup request that was filed is found again, the oldest first`() throws {
    let store = try Store(url: url)

    try store.add(request("b", after: 10))
    try store.add(request("a"))

    #expect(try store.requests() == [request("a"), request("b", after: 10)])
    #expect(try store.requests().first?.status == .pending)
  }

  @Test func `a decision on a Cleanup request is kept with what the Cleanup did`() throws {
    let store = try Store(url: url)
    try store.add(request("a"))
    var decided = request("a")
    decided.status = .done
    decided.decidedAt = epoch.addingTimeInterval(60)
    decided.outcome = CleanupRequest.Outcome(ended: 2, endedByForce: 1, survived: 0, refused: 0)

    try store.update(decided)

    #expect(try store.requests() == [decided])
    #expect(try store.requests(status: .pending).isEmpty)
    #expect(try store.requests(status: .done) == [decided])
  }

  @Test func `a Cleanup request filed through one connection is seen through another`() throws {
    try Store(url: url).add(request("a"))

    #expect(try Store(url: url).requests(status: .pending).map(\.id) == ["a"])
  }

  @Test func `a Cleanup request filed outside any Session has no requester`() throws {
    let store = try Store(url: url)
    let anonymous = CleanupRequest(
      id: "x", createdAt: epoch, requester: nil, reason: "", targets: [])

    try store.add(anonymous)

    #expect(try store.requests() == [anonymous])
  }

  @Test func `a Cleanup request filed inside a shared service is found again with its Harness`()
    throws
  {
    let store = try Store(url: url)
    let shared = CleanupRequest(
      id: "x", createdAt: epoch, requester: nil, engine: .openCode, reason: "", targets: [])

    try store.add(shared)

    #expect(try store.requests() == [shared])
    #expect(try store.requests().first?.requester == nil)
  }

  // MARK: History

  let alpha = Project(root: "/work/alpha")
  let first = SessionID(harness: .claudeCode, value: "s1")

  func bucket(
    at seconds: TimeInterval, cpu: Double, peak: UInt64 = 0, held: UInt64? = nil,
    kind: ProcessKind = .testRunner,
    session: SessionID? = SessionID(harness: .claudeCode, value: "s1")
  ) -> HistoryBucket {
    HistoryBucket(
      minute: epoch.addingTimeInterval(seconds), project: alpha, session: session, kind: kind,
      cpuSeconds: cpu, peakResidentBytes: peak, peakMemoryBytes: held ?? peak)
  }

  @Test func `CPU time recorded for the same minute is added up and the larger peak is kept`()
    throws
  {
    let store = try Store(url: url)

    try store.record([bucket(at: 0, cpu: 10, peak: 500)])
    try store.record([bucket(at: 0, cpu: 5, peak: 300)])

    #expect(
      try store.usageTotals(since: epoch)
        == [UsageTotal(project: alpha, session: first, kind: .testRunner, cpuSeconds: 15)])
    #expect(
      try store.usagePeaks(since: epoch)
        == [UsagePeak(project: alpha, session: first, residentBytes: 500, memoryBytes: 500)])
  }

  @Test func `a period leaves out what happened before it`() throws {
    let store = try Store(url: url)

    try store.record([bucket(at: -120, cpu: 100), bucket(at: 0, cpu: 10)])

    #expect(try store.usageTotals(since: epoch.addingTimeInterval(-60)).map(\.cpuSeconds) == [10])
  }

  @Test func `the peak of a Session is the most its kinds of process held in one minute`() throws {
    let store = try Store(url: url)

    try store.record([
      bucket(at: 0, cpu: 1, peak: 500), bucket(at: 0, cpu: 1, peak: 300, kind: .harness),
      bucket(at: 60, cpu: 1, peak: 600),
    ])

    #expect(try store.usagePeaks(since: epoch).map(\.residentBytes) == [800])
  }

  @Test func `what was held has a peak of its own, not always at the same time`() throws {
    let store = try Store(url: url)

    try store.record([
      bucket(at: 0, cpu: 1, peak: 900, held: 200),
      bucket(at: 0, cpu: 1, peak: 100, held: 90, kind: .harness),
      bucket(at: 60, cpu: 1, peak: 300, held: 250),
    ])
    try store.record([bucket(at: 0, cpu: 1, peak: 700, held: 400)])

    // In the first minute 900 + 100 were resident, and 400 + 90 held.
    #expect(
      try store.usagePeaks(since: epoch)
        == [UsagePeak(project: alpha, session: first, residentBytes: 1000, memoryBytes: 490)])
  }

  @Test func `what belongs to no Session is kept apart from the Sessions`() throws {
    let store = try Store(url: url)

    try store.record([bucket(at: 0, cpu: 4), bucket(at: 0, cpu: 6, session: nil)])

    let totals = try store.usageTotals(since: epoch)
    #expect(Set(totals.map(\.session)) == [first, nil])
    #expect(totals.first { $0.session == nil }?.cpuSeconds == 6)
  }

  @Test func `history and decided requests older than the retention are dropped`() throws {
    let store = try Store(url: url)
    try store.record([bucket(at: -100, cpu: 1), bucket(at: 0, cpu: 2)])
    var decided = request("old-decided", after: -100)
    decided.status = .denied
    decided.decidedAt = epoch.addingTimeInterval(-90)
    var recent = request("recent-decided", after: -100)
    recent.status = .denied
    recent.decidedAt = epoch
    for filed in [decided, recent, request("old-waiting", after: -100)] {
      try store.add(filed)
      try store.update(filed)
    }

    try store.prune(before: epoch.addingTimeInterval(-50))

    #expect(try store.usageTotals(since: .distantPast).map(\.cpuSeconds) == [2])
    #expect(try store.requests().map(\.id) == ["old-waiting", "recent-decided"])
  }

  @Test func `a report names each Session by the title that is remembered for it`() throws {
    let store = try Store(url: url)
    var memory = Memory.empty
    memory.sessions[first] = Memory.PastSession(
      project: alpha, title: "Fix login", markers: [:], lastSeenAt: epoch, endedAt: nil)
    try store.save(memory)
    try store.record([
      bucket(at: 0, cpu: 30, peak: 700), bucket(at: 0, cpu: 12, session: nil),
      bucket(at: -3600, cpu: 500),
    ])

    let report = try store.usageReport(since: epoch.addingTimeInterval(-60))

    #expect(report.rows.map(\.title) == ["Fix login", "Not tied to one Session"])
    #expect(report.rows.map(\.cpuSeconds) == [30, 12])
    #expect(report.rows.first?.peakResidentBytes == 700)
  }

  // MARK: Schema version

  @Test func `a store written by a newer version of the app is refused, not rewritten`() throws {
    _ = try Store(url: url)
    try pragma("user_version = \(Store.schemaVersion + 1)")

    #expect(throws: StoreError.self) {
      try Store(url: url)
    }
  }

  @Test func `a new store is marked with the version of its schema`() throws {
    _ = try Store(url: url)

    #expect(try pragma("user_version") == Store.schemaVersion)
  }

  struct Unreadable: Error {}

  /// Runs a pragma on the store's file directly and returns the number it answers with.
  @discardableResult
  func pragma(_ text: String) throws -> Int {
    var database: OpaquePointer?
    guard sqlite3_open(url.path, &database) == SQLITE_OK else { throw Unreadable() }
    defer { sqlite3_close(database) }
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, "PRAGMA \(text)", -1, &statement, nil) == SQLITE_OK else {
      throw Unreadable()
    }
    defer { sqlite3_finalize(statement) }
    return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
  }
}
