import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Testing

/// The figures the system gives about processes that do a known amount of work.
struct ProcessFiguresTests {
  let source = SystemProcessSource(markerNames: [])
  let megabyte = 1 << 20

  @Test(arguments: [("children", false), ("unheard-children", true)])
  func `what short-lived children used is measured at their parent, and only once`(
    mode: String, isCreditedTwice: Bool
  ) throws {
    let parent = try WorkingHelper(mode, 50)
    defer { parent.letGo() }

    let before = source.snapshot(refreshingOtherUsers: false)
    let microseconds = try parent.work().compactMap(Double.init)
    let after = source.snapshot(refreshingOtherUsers: false)

    let record = try #require(after.processes.first { $0.pid == parent.pid })
    let percent = Usage(previous: before, current: after)[record.key].collectedPercent
    let measured = percent / 100 * ((after.awake - before.awake) / .seconds(1))
    // Each child says what it used, but not what its own end costs. Counted twice, it would be
    // two times as much.
    let reported = microseconds.reduce(0, +) / 1_000_000
    #expect(microseconds.count == 4)
    #expect(measured > reported * 0.95)
    #expect(measured < reported * 1.5)
    #expect(record.countsChildrenTwice == isCreditedTwice)
  }

  @Test func `memory a process takes shows in its footprint`() throws {
    let helper = try WorkingHelper("allocate", 64)
    defer { helper.letGo() }

    let before = try #require(source.record(for: helper.pid)?.footprintBytes)
    _ = try helper.work()
    let after = try #require(source.record(for: helper.pid)?.footprintBytes)

    #expect(after >= before + UInt64(64 * megabyte))
    #expect(after < before + UInt64(128 * megabyte))
  }

  @Test func `what a process writes to the disk is counted in bytes`() throws {
    let scratch = try TemporaryDirectory()
    let helper = try WorkingHelper("write", 8, in: scratch.url)
    defer { helper.letGo() }

    let before = try #require(source.record(for: helper.pid)?.disk)
    _ = try helper.work()
    let after = try #require(source.record(for: helper.pid)?.disk)

    #expect(after.written >= before.written + UInt64(8 * megabyte))
    #expect(after.written < before.written + UInt64(16 * megabyte))
  }

  @Test func `a process that ignores a polite request to end is known for it`() throws {
    let polite = try Helper.sleeping()
    defer { polite.terminate() }
    let stubborn = Process()
    stubborn.executableURL = Helper.url
    stubborn.arguments = ["ignore-term", "30"]
    try stubborn.run()
    defer { kill(stubborn.processIdentifier, SIGKILL) }

    // It takes the process a moment to get as far as ignoring the request.
    let deadline = ContinuousClock.now + .seconds(4)
    while source.record(for: stubborn.processIdentifier)?.ignoresPoliteRequest != true,
      ContinuousClock.now < deadline
    {
      usleep(10_000)
    }

    let processes = source.snapshot(refreshingOtherUsers: false).processes
    #expect(
      processes.first { $0.pid == stubborn.processIdentifier }?.ignoresPoliteRequest == true)
    #expect(processes.first { $0.pid == polite.processIdentifier }?.ignoresPoliteRequest == false)
  }
}
