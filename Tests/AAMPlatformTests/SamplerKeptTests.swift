import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// How what a person keeps goes on from one look to the next, and to the next start of the app.
struct SamplerKeptTests {
  /// `npm run dev`, which was kept as soon as it ran.
  static let npm = ProcessRecord.make(
    200, path: "/opt/bin/node", arguments: ["npm run dev"], startedAfter: -3600)
  static let kept = Kept(key: npm.key, name: "npm", since: epoch)

  /// It was started a moment after that.
  static func server(below parent: Int32) -> ProcessRecord {
    .make(
      201, parent: parent, path: "/opt/bin/node", arguments: ["node", "server.js"], startedAfter: 5)
  }

  static let joined = Kept(key: server(below: 1).key, name: "node", since: epoch)

  let scratch: TemporaryDirectory
  let store: Store

  init() throws {
    scratch = try TemporaryDirectory()
    store = try Store(url: scratch.url.appendingPathComponent("aam.sqlite"))
    try store.keep([Self.kept])
  }

  /// A run of the app that sees these processes, so many seconds after `epoch`.
  func sampler(_ looks: (seconds: Double, processes: [ProcessRecord])...) -> Sampler {
    let source = ScriptedSource(
      looks.map { Snapshot(takenAt: epoch.addingTimeInterval($0.seconds), processes: $0.processes) }
    )
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]), store: store,
      settings: Sampler.Settings(), ownUser: 501)
  }

  static func pids(_ kept: [Kept]) -> [Int32] { kept.map(\.key.pid).sorted() }

  @Test func keepReadMustSucceedOnThisLook() async throws {
    let source = ScriptedSource([Snapshot(takenAt: epoch, processes: [Self.npm])])
    let absent = Sampler(
      source: source, observer: Observer(source: source, adapters: []), store: nil, ownUser: 501)
    let settings = Sampler.Settings(
      cleanupRules: CleanupRules(enabled: [.leftovers]), canNotify: true)
    await absent.update(settings)
    #expect(await absent.tick().cleanup.pause == .dataUnavailable)
    let sampler = sampler((10, [Self.npm]), (20, [Self.npm]), (30, [Self.npm]))
    await sampler.update(settings)
    let kept = await sampler.tick()
    #expect(kept.cleanup.pause == nil && kept.facts.kept == [Self.kept])
    try store.stopKeeping([Self.npm.key])
    let empty = await sampler.tick()
    #expect(empty.cleanup.pause == nil && empty.facts.kept.isEmpty)
    try Database(url: scratch.url.appendingPathComponent("aam.sqlite")).execute("DROP TABLE kept")
    let failed = await sampler.tick()
    #expect(failed.cleanup.pause == .dataUnavailable && failed.cleanup.order == nil)
  }

  @Test func `what something kept has started is kept from then on when that ends`() async throws {
    let sampler = sampler(
      (10, [Self.npm, Self.server(below: 200)]), (20, [Self.server(below: 1)]))

    #expect(await sampler.tick().facts.kept == [Self.kept])
    #expect(try store.kept() == [Self.kept])

    #expect(await sampler.tick().facts.kept == [Self.joined])
    #expect(Set(try store.kept()) == [Self.kept, Self.joined])
    let next = self.sampler((30, [Self.server(below: 1)]))
    #expect(await next.tick().facts.kept == [Self.joined])
  }

  /// npm ends while the app does not run, so nobody sees that the server hung below it.
  @Test func `what has run for a minute is kept although npm ends between two runs of the app`()
    async throws
  {
    let sampler = sampler(
      (10, [Self.npm, Self.server(below: 200)]), (64, [Self.npm, Self.server(below: 200)]),
      (65, [Self.npm, Self.server(below: 200)]))
    _ = await sampler.tick()
    _ = await sampler.tick()
    #expect(try store.kept() == [Self.kept])
    #expect(Self.pids(await sampler.tick().facts.kept) == [200, 201])

    let next = self.sampler((90, [Self.server(below: 1)]))
    #expect(await next.tick().facts.kept == [Self.joined])
  }

  /// The person has let go of npm meanwhile. It still runs, and so does what it has started.
  @Test func `what was given back does not come back`() async throws {
    let both = [Self.npm, Self.server(below: 200)]
    let sampler = sampler((10, both), (20, both), (90, both), (100, [Self.server(below: 1)]))
    _ = await sampler.tick()

    try store.stopKeeping([Self.npm.key])

    for _ in 0..<3 { #expect(await sampler.tick().facts.kept == []) }
    #expect(try store.kept() == [])
  }

  @Test func `what cannot be written down is kept all the same and tried once more`() async throws {
    let alone = [Self.server(below: 1)]
    let sampler = sampler((10, [Self.npm, Self.server(below: 200)]), (20, alone), (30, alone))
    _ = await sampler.tick()
    let file = try Database(url: scratch.url.appendingPathComponent("aam.sqlite"))
    try file.execute(
      """
      CREATE TRIGGER refusal BEFORE INSERT ON kept
      BEGIN SELECT RAISE(ABORT, 'not now'); END
      """)

    #expect(await sampler.tick().facts.kept == [Self.joined])
    #expect(try store.kept() == [Self.kept])

    try file.execute("DROP TRIGGER refusal")
    #expect(await sampler.tick().facts.kept == [Self.joined])
    #expect(Set(try store.kept()) == [Self.kept, Self.joined])
  }
}
