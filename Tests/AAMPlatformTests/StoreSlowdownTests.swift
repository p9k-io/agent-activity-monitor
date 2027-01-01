import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What is written down about everything that is slowed down. Whoever is slow and not in there may
/// stay slow for good.
struct StoreSlowdownTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  static func key(_ pid: Int32) -> ProcessRecord.Key {
    // Not every such number is the same again after a detour over another epoch or over text.
    .init(pid: pid, startedAt: epoch.addingTimeInterval(Double(pid) + 0.123457))
  }

  static func slowdown(
    _ root: Int32, _ others: Int32..., since seconds: TimeInterval = 600.7654321
  ) -> Slowdown {
    Slowdown(
      root: key(root), name: "gradle", members: ([root] + others).map(key),
      since: epoch.addingTimeInterval(seconds))
  }

  /// What a look says about a slowdown.
  static func change(
    _ slowdown: Slowdown, joined: [Int32] = [], left: [Int32] = [], isOver: Bool = false
  ) -> SlowdownWatch.Change {
    SlowdownWatch.Change(
      of: slowdown, joined: joined.map(key), left: Set(left.map(key)), isOver: isOver)
  }

  /// Somebody has done this to the file while nobody looked.
  func change(_ sql: String) throws { try Database(url: url).execute(sql) }

  /// Who is in which slowdown, by the number of the process a person has asked for.
  func members(in store: Store) throws -> [Int32: [Int32]] {
    Dictionary(
      uniqueKeysWithValues: try store.slowdowns().map { ($0.root.pid, $0.members.map(\.pid)) })
  }

  // MARK: What survives the app

  /// Version 1 of the file knew nothing of this. A record is told from a later one of the same
  /// process by its date, so that has to be the very same one.
  @Test(arguments: [1, 2])
  func `a slowdown is still written down when the file is opened again`(version: Int) throws {
    if version == 1 { try change(StoreMigrationTests.firstSchema) }
    let slowdowns = [Self.slowdown(200, 201, 202), Self.slowdown(300, since: 700.1)]

    // As the app opens it. Only the app may slow something down.
    let store = try Store(url: url, upgrading: true)
    #expect(try store.slowdowns() == [])
    for slowdown in slowdowns { try store.save(slowdown) }

    #expect(try Store(url: url).slowdowns() == slowdowns)
  }

  /// Whoever is slow would stay so if somebody took one for the other.
  @Test func `that nothing is slowed down is not the same as that nobody can tell`() throws {
    let store = try Store(url: url)
    #expect(try store.slowdowns() == [])

    try change("DROP TABLE slowdowns")

    #expect(throws: StoreError.self) { try store.slowdowns() }
    #expect(throws: StoreError.self) { try store.save(Self.slowdown(200)) }
  }

  /// Whatever runs below that one is found all the same.
  @Test func `when nobody understands who is slow it is the one a person has asked for`() throws {
    let store = try Store(url: url)
    try store.save(Self.slowdown(200, 201))
    try change("UPDATE slowdowns SET members = 'everybody'")

    #expect(try members(in: store) == [200: [200]])
  }

  // MARK: What a person asks for

  /// Some of them may have been found since, and nobody but the record knows that they are slow.
  @Test func `whoever was slow already stays in there when the same is slowed down again`() throws {
    let store = try Store(url: url)
    try store.save(Self.slowdown(200, 201, 202))

    try store.save(Self.slowdown(200, 202, 203, since: 900))

    let record = try #require(try store.slowdowns().first)
    #expect(try store.slowdowns().count == 1)
    #expect(record.members.map(\.pid) == [200, 202, 203, 201])
    // So may be somebody who was started since the first time and is not in there yet.
    #expect(record.since < Self.slowdown(200).since)
  }

  /// Otherwise the end of the first one would speed up what a person has slowed down since.
  @Test func `the latest wish holds for whoever is in two slowdowns`() throws {
    let store = try Store(url: url)
    try store.save(Self.slowdown(200, 201, 202, 203))

    try store.save(Self.slowdown(202, 203, since: 900))

    #expect(try members(in: store) == [200: [200, 201], 202: [202, 203]])
  }

  @Test func `whoever turns up while something is slowed down is written down as well`() throws {
    let store = try Store(url: url)
    let first = Self.slowdown(200, 201)
    let second = Self.slowdown(300, since: 700)
    try store.save(first)
    try store.save(second)

    let record = try store.add([201, 301, 300].map(Self.key), to: second)

    #expect(record?.members.map(\.pid) == [300, 201, 301])
    #expect(try members(in: store) == [200: [200], 300: [300, 201, 301]])
  }

  @Test func `whoever could not be slowed down is not written down any longer`() throws {
    let store = try Store(url: url)
    let slowdown = Self.slowdown(200, 201, 202)
    try store.save(slowdown)

    try store.remove([201, 209].map(Self.key), from: slowdown)

    #expect(try members(in: store) == [200: [200, 202]])
  }

  // MARK: What a look says

  @Test func `a look writes down who has joined and who has left`() throws {
    let store = try Store(url: url)
    let first = Self.slowdown(200, 201, 202)
    let second = Self.slowdown(300, 301)
    for slowdown in [first, second] { try store.save(slowdown) }

    try store.follow([
      Self.change(first, joined: [203, 204, 202], left: [200, 201]),
      Self.change(second, isOver: true),
    ])

    #expect(try members(in: store) == [200: [202, 203, 204]])
  }

  /// The app looks on one thread, and a person slows something down on another.
  @Test func `a look takes nobody from what was slowed down since it has read the records`() throws
  {
    let store = try Store(url: url)
    let first = Self.slowdown(200, 201)
    try store.save(first)
    try store.save(Self.slowdown(201, 202, since: 900))

    try store.follow([Self.change(first, joined: [201, 202, 203])])

    #expect(try members(in: store) == [200: [200, 203], 201: [201, 202]])
  }

  /// Somebody else has ended it meanwhile. What is slow then has to be given back, not written
  /// down once more.
  @Test func `nothing brings back a record that is gone`() throws {
    let store = try Store(url: url)
    let slowdown = Self.slowdown(200, 201)
    try store.save(slowdown)
    try store.follow([Self.change(slowdown, isOver: true)])

    try store.follow([Self.change(slowdown, joined: [202])])
    #expect(try store.add([Self.key(203)], to: slowdown) == nil)
    try store.remove([Self.key(201)], from: slowdown)

    #expect(try store.slowdowns() == [])
  }

  /// The same process was slowed down again since the look, and that has only begun.
  @Test func `what is said about a slowdown does not touch a later one of the same process`() throws
  {
    let store = try Store(url: url)
    let old = Self.slowdown(200, 201)
    let new = Self.slowdown(200, 202, since: 900)
    try store.save(old)
    try store.save(new)
    let written = try store.slowdowns()

    try store.follow([Self.change(old, joined: [203], left: [202])])
    try store.follow([Self.change(old, isOver: true)])
    #expect(try store.add([Self.key(204)], to: old) == nil)
    try store.remove([Self.key(202)], from: old)

    #expect(try store.slowdowns() == written)
  }

  /// Most looks have nothing to say, and each of them would hold up the app.
  @Test func `a look that has nothing to say does not wait for somebody else who writes`() throws {
    let store = try Store(url: url)
    let somebody = try Database(url: url)
    try somebody.execute("BEGIN IMMEDIATE")

    try store.follow([])

    try somebody.execute("ROLLBACK")
  }
}
