import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// The journal of Cleanups, and what a person has chosen to keep.
struct StoreCleanupTests {
  static let day: TimeInterval = 24 * 3600

  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  static func record(
    _ id: String, daysAgo days: Double = 0, _ cause: CleanupRecord.Cause = .person,
    held: UInt64 = 0
  ) -> CleanupRecord {
    CleanupRecord(
      id: id, at: epoch.addingTimeInterval(-days * day), cause: cause, things: 3,
      programs: ["node", "esbuild"],
      outcome: CleanupRequest.Outcome(ended: 6, endedByForce: 0, survived: 1, refused: 0),
      heldBytes: held, usedBefore: 48 << 30, usedAfter: nil)
  }

  static func kept(
    _ pid: Int32, name: String = "vite", startedAfter seconds: TimeInterval = 0
  ) -> Kept {
    Kept(
      key: .init(pid: pid, startedAt: epoch.addingTimeInterval(seconds + 0.123456)), name: name,
      since: epoch.addingTimeInterval(60))
  }

  /// Somebody has done this to the file while nobody looked.
  func change(_ sql: String) throws { try Database(url: url).execute(sql) }

  // MARK: The file

  /// Version 1 of the file knew neither of them.
  @Test(arguments: [1, 2])
  func `both are in the file, whichever version of the app has made it`(version: Int) throws {
    if version == 1 { try change(StoreMigrationTests.firstSchema) } else { _ = try Store(url: url) }
    let record = Self.record("a", .rule(.leftovers), held: 412 << 20)

    let store = try Store(url: url, upgrading: true)
    #expect(try store.cleanups(since: .distantPast).isEmpty)
    #expect(try store.kept().isEmpty)
    try store.add(record)
    try store.keep([Self.kept(200)])

    let later = try Store(url: url)
    #expect(try later.cleanups(since: .distantPast) == [record])
    #expect(try later.kept() == [Self.kept(200)])
  }

  // MARK: The journal

  @Test func `the journal is read from the latest entry on, back to a date`() throws {
    let store = try Store(url: url)
    let records = [
      Self.record("today", .request("1a2b3c4d")),
      Self.record("this week", daysAgo: 6.9, .rule(.idleDevServers)),
      Self.record("last week", daysAgo: 7.1),
    ]
    for record in records.reversed() { try store.add(record) }

    #expect(try store.cleanups(since: epoch - 7 * Self.day) == Array(records.prefix(2)))
    #expect(try store.cleanups(since: epoch - 8 * Self.day) == records)
  }

  /// It is written as soon as the Cleanup is over, and once more when there is more to say.
  @Test func `an entry that is written again replaces the one from before`() throws {
    let store = try Store(url: url)
    let first = Self.record("a", .request("1a2b3c4d"), held: 5)
    let completed = CleanupRecord(
      id: "a", at: first.at, cause: first.cause, things: 4, programs: ["node"],
      outcome: CleanupRequest.Outcome(ended: 7, endedByForce: 0, survived: 0, refused: 0),
      heldBytes: 7, usedBefore: 48 << 30, usedAfter: 44 << 30)
    let other = Self.record("b", daysAgo: 1, held: 1)

    for record in [first, other, completed] { try store.add(record) }

    #expect(try store.cleanups(since: .distantPast) == [completed, other])
    #expect(
      try store.cleanupTotal(since: .distantPast) == CleanupTotal(cleanups: 2, heldBytes: 8))
  }

  @Test func `what a week of Cleanups came to is added up`() throws {
    let store = try Store(url: url)
    #expect(
      try store.cleanupTotal(since: epoch - 7 * Self.day) == CleanupTotal(cleanups: 0, heldBytes: 0)
    )
    try store.add(Self.record("a", held: 3 << 30))
    try store.add(Self.record("b", daysAgo: 6, held: 5))
    try store.add(Self.record("c", daysAgo: 8, held: 7 << 30))

    #expect(
      try store.cleanupTotal(since: epoch - 7 * Self.day)
        == CleanupTotal(cleanups: 2, heldBytes: 3 << 30 + 5))
  }

  @Test func `an entry goes when it is too old`() throws {
    let store = try Store(url: url)
    try store.add(Self.record("new", daysAgo: 29))
    try store.add(Self.record("old", daysAgo: 31))

    try store.pruneCleanup(before: epoch - 30 * Self.day, running: [])

    #expect(try store.cleanups(since: .distantPast).map(\.id) == ["new"])
  }

  /// Somebody else may write down what this version has no word for.
  @Test func `an entry nobody understands is left out, and what it freed counts`() throws {
    let store = try Store(url: url)
    try store.add(Self.record("a", held: 3))
    try store.add(Self.record("b", held: 4))
    try change("UPDATE cleanups SET cause = 'rule:everything' WHERE id = 'b'")

    #expect(try store.cleanups(since: .distantPast).map(\.id) == ["a"])
    #expect(try store.cleanupTotal(since: .distantPast) == CleanupTotal(cleanups: 2, heldBytes: 7))
  }

  // MARK: Keep

  @Test func `something is kept until a person lets go of it`() throws {
    let store = try Store(url: url)
    try store.keep([Self.kept(200), Self.kept(201, name: "esbuild")])
    try store.keep([Self.kept(200, name: "another name"), Self.kept(300)])
    #expect(
      Set(try store.kept()) == [
        Self.kept(200), Self.kept(201, name: "esbuild"), Self.kept(300),
      ])

    try store.stopKeeping([Self.kept(200).key, Self.kept(300, startedAfter: 5).key])

    #expect(Set(try store.kept().map(\.key.pid)) == [201, 300])
  }

  @Test func `what has ended is not kept any longer`() throws {
    let store = try Store(url: url)
    try store.keep([Self.kept(200), Self.kept(201), Self.kept(202)])

    // Another process has got the number of the last one.
    let running: Set = [Self.kept(200).key, Self.kept(202, startedAfter: 90).key]
    try store.pruneCleanup(before: epoch, running: running)

    #expect(try store.kept() == [Self.kept(200)])
  }

  /// `aam` never clears up, and somebody else may have the number by now.
  @Test func `what has ended is not told as kept, although it is still written down`() throws {
    let store = try Store(url: url)
    try store.keep([Self.kept(200), Self.kept(201), Self.kept(202)])
    let snapshot = Snapshot(
      takenAt: epoch,
      processes: [
        .make(200, path: "/opt/bin/node", startedAfter: 0.123456),
        .make(202, path: "/opt/bin/node", startedAfter: 90),
      ])

    #expect(try store.kept(in: snapshot) == [Self.kept(200)])
    #expect(try store.kept().count == 3)
  }

  /// The system could not list them. A rule would end what a person has chosen to keep.
  @Test func `nothing is forgotten when nothing seems to run`() throws {
    let store = try Store(url: url)
    try store.keep([Self.kept(200)])

    try store.pruneCleanup(before: epoch, running: [])

    #expect(try store.kept() == [Self.kept(200)])
  }

  /// A rule must not take one for the other.
  @Test func `that nothing is kept is not the same as that nobody can tell`() throws {
    let store = try Store(url: url)
    #expect(try store.kept() == [])

    try change("DROP TABLE kept")

    #expect(throws: StoreError.self) { try store.kept() }
  }
}
