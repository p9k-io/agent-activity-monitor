import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// The thresholds a person chooses in the app decide what is Stale for the command line tool too.
struct SharedThresholdsTests {
  let scratch: TemporaryDirectory
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    url = scratch.url.appendingPathComponent("aam.sqlite")
  }

  @Test func `the thresholds a person chose are kept, and until then the defaults hold`() throws {
    let store = try Store(url: url)
    let chosen = StaleThresholds(idleSession: .seconds(5400), orphan: .seconds(60))
    #expect(try store.staleThresholds() == StaleThresholds())

    try store.save(chosen)

    #expect(try Store(url: url).staleThresholds() == chosen)
  }

  @Test func `thresholds nobody can read are as good as none`() throws {
    let store = try Store(url: url)
    try store.save(StaleThresholds(orphan: .seconds(60)))
    try Database(url: url).execute(
      "UPDATE meta SET value = 'an hour or so' WHERE key = 'stale_thresholds'")

    #expect(try store.staleThresholds() == StaleThresholds())
  }

  // MARK: From the app to the command line tool

  /// A Mac on which one Session has done nothing for two hours.
  let snapshot = Snapshot.of(.make(100, path: "/opt/bin/claude", startedAfter: -7200))
  let adapter = ClaudeLike(lastActivityAt: epoch.addingTimeInterval(-7200))

  func app() throws -> Sampler {
    let source = ScriptedSource([snapshot])
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [adapter]),
      store: try Store(url: url), ownUser: 501)
  }

  /// The command line tool, with its own connection to the store.
  func tool(store: Store?) -> Monitor {
    Monitor(
      observer: Observer(source: ScriptedSource([snapshot]), adapters: [adapter]), store: store,
      ownUser: 501)
  }

  /// What the command line tool finds.
  func findings(store: Store?) -> [StaleFinding] {
    let tool = tool(store: store)
    return tool.findings(in: tool.look())
  }

  @Test func `both find the same, whatever a person chose in the app`() async throws {
    let app = try app()
    await app.update(Sampler.Settings())
    let lenient = await app.tick().findings
    #expect(lenient.isEmpty)
    #expect(try findings(store: Store(url: url)) == lenient)

    await app.update(Sampler.Settings(thresholds: StaleThresholds(idleSession: .seconds(3600))))
    let strict = await app.tick().findings

    #expect(strict.map(\.kind) == [.idleSession])
    #expect(try findings(store: Store(url: url)) == strict)
  }

  @Test func `without a store the command line tool goes by the defaults`() {
    #expect(tool(store: nil).look().thresholds == StaleThresholds())
    #expect(findings(store: nil).isEmpty)
  }

  @Test func `thresholds are written when a person changes them, and only then`() async throws {
    let app = try app()
    await app.update(Sampler.Settings(thresholds: StaleThresholds(orphan: .seconds(60))))
    let counter = try WriteCounter(url)

    // As at every start of the app, and when a person changes something else.
    await app.update(
      Sampler.Settings(
        thresholds: StaleThresholds(orphan: .seconds(60)),
        cleanupRules: CleanupRules(enabled: [.leftovers])))
    #expect(try counter.take() == [:])
    await app.update(Sampler.Settings(thresholds: StaleThresholds(orphan: .seconds(90))))

    #expect(try counter.take() == ["meta": 1])
  }
}
