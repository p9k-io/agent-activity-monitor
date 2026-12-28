import AAMCleanup
import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Every process these tests end is one they started themselves.
@Suite(.timeLimit(.minutes(1)))
struct SystemControlTests {
  let source = SystemProcessSource(markerNames: [])

  @Test func `a process is ended`() async throws {
    let helper = try Helper.start("sleep")
    defer { helper.process.terminate() }
    let key = try #require(source.record(for: helper.pid)).key

    let result = await SystemControl(source: source).end([key], byForce: false)

    #expect(result.ended == [key])
    await helper.exit()
  }

  @Test func `what is no simulator is not shut down`() async {
    #expect(await !SystemControl(source: source).shutDownSimulator(device: "all"))
  }

  @Test func `nobody is slowed down when it cannot be written down`() async throws {
    let helper = try Helper.start("sleep")
    defer { helper.process.terminate() }
    let key = try #require(source.record(for: helper.pid)).key
    let look = source.snapshot(refreshingOtherUsers: false)
    let slowdown = Slowdown(root: key, name: "helper", members: [key], since: look.takenAt)

    let slowed = await SystemControl(source: source).slowDown(slowdown, from: look, store: nil)

    #expect(slowed == nil)
  }
}
