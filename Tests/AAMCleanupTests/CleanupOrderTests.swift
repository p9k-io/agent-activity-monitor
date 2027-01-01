import AAMPlatform
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup
@testable import AAMCore

/// What becomes of a Cleanup the rules have decided. Every process that ends here is one the test
/// has started itself.
@Suite(.timeLimit(.minutes(1)))
struct CleanupOrderTests {
  /// Whatever runs there was left behind by a Session that ended after the first look. More than a
  /// minute from one look to the next would be time in which nobody has looked.
  let scene: CleanupScene

  init() throws { scene = try CleanupScene(secondsBetweenLooks: 50, rules: [.leftovers]) }

  /// The first look at which a rule wants something to end.
  func lookWithOrder() async throws -> Sample {
    for _ in 0..<20 {
      let sample = await scene.look()
      if sample.cleanup.order != nil { return sample }
    }
    throw RunningHelper.Missing()
  }

  /// The app carries out what the rules want to end at a look.
  ///
  /// - Parameters:
  ///   - path: The only program it may touch.
  ///   - seconds: How long after the look.
  ///   - isHeard: What macOS answers when it is asked whether it shows notifications.
  func carryOut(
    _ look: Sample, onlyEnd path: String? = nil, after seconds: TimeInterval = 1,
    isHeard: Bool = true
  ) async -> CleanupOrderReport? {
    await scene.control(onlyEnd: path).carryOutOrder(
      on: look, of: scene.sampler, ifHeard: { isHeard }, at: { look.takenAt + seconds })
  }

  /// What the rules leave to a person at the next look, and why.
  func obstacles() async -> [AutomaticCleanup.Obstacle] {
    let cleanup = await scene.look().cleanup
    #expect(cleanup.order == nil)
    return cleanup.held.flatMap(\.obstacles)
  }

  // MARK: What ends

  @Test func `what a rule has found ends, and nothing it has started since`() async throws {
    let helper = try scene.startStarter()
    let key = try await scene.key(helper.pid)
    let look = try await lookWithOrder()
    let child = try await scene.key(helper.work())

    let report = await carryOut(look)

    #expect(!Helper.isRunning(key))
    #expect(Helper.isRunning(child))
    let held = Format.memory(look.cleanup.order?.targets.first?.memoryBytes ?? 0)
    #expect(
      report?.text == "1 leftover of an ended Session is gone: 1 process. It held \(held).")
  }

  @Test func `what does not exit goes on, and is left to a person from then on`() async throws {
    let helper = try scene.start("ignore-term")
    try await helper.untilItListens(\.ignoresPoliteRequest)
    let key = try await scene.key(helper.pid)
    let look = try await lookWithOrder()

    let report = try #require(await carryOut(look))

    #expect(Helper.isRunning(key))
    #expect(report.text == nil)
    #expect(report.records.isEmpty)
    #expect(await obstacles().contains(.didNotExit))
  }

  /// Otherwise it would be tried again every minute.
  @Test func `what may not be touched is left to a person as well`() async throws {
    let key = try await scene.key(scene.start("sleep").pid)
    let look = try await lookWithOrder()

    let report = await carryOut(look, onlyEnd: "/opt/bin/not-there")

    #expect(Helper.isRunning(key))
    #expect(report != nil)
    #expect(report?.text == nil)
    #expect(await obstacles().contains(.didNotExit))
  }

  /// The Mac may have slept in between, and whatever has changed since then nobody knows.
  @Test(arguments: [6.0, 3600, -1])
  func `an order that is not fresh ends nothing, and can be given again`(
    age: TimeInterval
  ) async throws {
    let key = try await scene.key(scene.start("sleep").pid)
    let look = try await lookWithOrder()

    let report = await carryOut(look, after: age)

    #expect(report == nil)
    #expect(Helper.isRunning(key))
    #expect(try await lookWithOrder().cleanup.order?.targets.map(\.key) == [key])
  }

  // MARK: Who would hear of it

  /// macOS does not say when a person has switched notifications off.
  @Test func `nothing ends when nobody would hear of it, and the order can be given again`()
    async throws
  {
    let key = try await scene.key(scene.start("sleep").pid)
    let look = try await lookWithOrder()

    let report = await carryOut(look, isHeard: false)

    #expect(report == nil)
    #expect(Helper.isRunning(key))
    #expect(try await lookWithOrder().cleanup.order?.targets.map(\.key) == [key])
  }

  @Test func `macOS is asked only when something is to end`() async throws {
    let key = try await scene.key(scene.start("sleep").pid)
    let asked = Mutex(0)
    var looks = [await scene.look()]
    while looks.last?.cleanup.order == nil, looks.count < 20 { looks.append(await scene.look()) }

    for look in looks {
      #expect(asked.withLock(\.self) == 0)
      _ = await scene.control().carryOutOrder(
        on: look, of: scene.sampler,
        ifHeard: {
          asked.withLock { $0 += 1 }
          return Helper.isRunning(key)
        }, at: { look.takenAt })
    }

    #expect(asked.withLock(\.self) == 1)
    #expect(!Helper.isRunning(key))
  }

  /// macOS can take its time to answer, and the Mac may even have slept meanwhile.
  @Test func `an order that has grown old while macOS was asked ends nothing`() async throws {
    let key = try await scene.key(scene.start("sleep").pid)
    let look = try await lookWithOrder()
    let now = Mutex(look.takenAt)

    let report = await scene.control().carryOutOrder(
      on: look, of: scene.sampler,
      ifHeard: {
        now.withLock { $0 += 6 }
        return true
      }, at: { now.withLock(\.self) })

    #expect(report == nil)
    #expect(Helper.isRunning(key))
  }

  // MARK: What is told

  static func finding(_ kind: StaleFinding.Kind, _ process: ProcessRecord) -> StaleFinding {
    StaleFinding(
      kind: kind,
      reason: kind == .idleDevServer
        ? .serverIdle(since: .distantPast) : .orphan(formerSession: nil, since: nil),
      title: "worker", project: nil, session: nil, processes: [process.key],
      memoryBytes: process.memoryBytes)
  }

  /// The one the leftover has started is a dev server of its own, so either rule would end it.
  @Test func `two rules make two entries and one text, and what both wanted counts once`()
    async throws
  {
    let leftover = try scene.start("tree")
    let server = try #require(try await leftover.family(of: 1).first)
    let other = try scene.start("sleep")
    let otherServer = try #require(Helper.source.record(for: other.pid))
    var look = await scene.look()
    let own = [leftover.pid, server.pid, otherServer.pid]
    let targets = own.compactMap(look.observation.tree.process)
    look.cleanup.order = AutomaticCleanup.Order(
      takenAt: look.takenAt,
      findings: [
        .leftovers: [Self.finding(.ownerlessLeftover, targets[0])],
        .idleDevServers: targets.dropFirst().map { Self.finding(.idleDevServer, $0) },
      ], targets: targets)

    let report = try #require(await carryOut(look))

    #expect(targets.map(\.key).allSatisfy { !Helper.isRunning($0) })
    let held = Format.memory(targets.reduce(0) { $0 + $1.memoryBytes })
    #expect(
      report.text
        == "1 leftover of an ended Session and 2 dev servers are gone: 3 processes. "
        + "They held \(held).")
    let entries = report.records
    #expect(entries.map(\.at) == [look.takenAt + 1, look.takenAt + 1])
    #expect(entries.map(\.cause) == [.rule(.leftovers), .rule(.idleDevServers)])
    #expect(entries.map(\.things) == [1, 2])
    #expect(entries.map(\.outcome.ended) == [1, 2])
  }
}
