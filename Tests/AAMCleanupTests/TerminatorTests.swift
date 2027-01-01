import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Testing

@testable import AAMCleanup

/// Every process these tests end is one they started themselves.
@Suite(.timeLimit(.minutes(1)))
struct TerminatorTests {
  let source = SystemProcessSource(markerNames: [])

  func terminator(grace: Duration = .seconds(2)) -> Terminator {
    Terminator(source: source, grace: grace)
  }

  func key(of helper: RunningHelper) throws -> ProcessRecord.Key {
    try #require(source.record(for: helper.pid)).key
  }

  @Test func `a process asked to end exits and is reported as ended`() async throws {
    let helper = try Helper.start("sleep")
    defer { helper.process.terminate() }
    let key = try key(of: helper)

    let result = await terminator().end([key])

    #expect(result.ended == [key])
    #expect(result.endedByForce.isEmpty)
    #expect(result.survived.isEmpty)
    await helper.exit()
    #expect(helper.process.terminationReason == .uncaughtSignal)
    #expect(helper.process.terminationStatus == SIGTERM)
  }

  @Test func `a process that ignores the request is ended by force after the grace period`()
    async throws
  {
    let helper = try Helper.start("ignore-term")
    // Give the helper a moment to start ignoring the signal.
    try await Task.sleep(for: .milliseconds(300))
    let key = try key(of: helper)
    defer { stop(key) }

    let result = await terminator(grace: .milliseconds(400)).end([key])

    #expect(result.ended.isEmpty)
    #expect(result.endedByForce == [key])
    await helper.exit()
    #expect(helper.process.terminationStatus == SIGKILL)
  }

  @Test func `without force, a process that ignores the request goes on`() async throws {
    let helper = try Helper.start("ignore-term")
    try await helper.untilItListens(\.ignoresPoliteRequest)
    let key = try key(of: helper)
    defer { stop(key) }

    let result = await terminator(grace: .milliseconds(300)).end([key], byForce: false)

    #expect(result.survived == [key])
    #expect(result.ended.isEmpty && result.endedByForce.isEmpty)
    #expect(Helper.isRunning(key))
  }

  /// The process `helper` started, once it is there.
  func child(of helper: RunningHelper) async throws -> ProcessRecord {
    try #require(try await helper.family(of: 1).first)
  }

  /// Ends a process a test started, and only if it is still that process.
  func stop(_ key: ProcessRecord.Key) { Helper.stop(key) }

  @Test func `a target and what it started end when both were confirmed`() async throws {
    let helper = try Helper.start("tree")
    defer { helper.process.terminate() }
    let parent = try key(of: helper)
    let child = try await child(of: helper)
    defer { stop(child.key) }

    let result = await terminator().end([parent, child.key])

    #expect(Set(result.ended) == [parent, child.key])
    #expect(source.record(for: child.pid).map { !$0.isZombie } != true)
  }

  @Test func `what was not confirmed is left running, whatever started it`() async throws {
    let helper = try Helper.start("tree")
    defer { helper.process.terminate() }
    let parent = try key(of: helper)
    let child = try await child(of: helper)
    defer { stop(child.key) }

    let result = await terminator().end([parent])

    #expect(result.ended == [parent])
    #expect(source.record(for: child.pid)?.key == child.key)
  }

  /// It may be what the program does to end cleanly.
  @Test func `what a process starts when it is asked to end goes on, and is told`() async throws {
    let helper = try Helper.start("tidy-up")
    try await helper.untilItListens(\.ignoresPoliteRequest)
    let key = try key(of: helper)
    defer { stop(key) }
    let before = Helper.look()
    let shown = try Helper.proposal(for: .process(key, withWhatItStarted: true), in: before)

    let result = await terminator().carryOut(shown)

    let left = Aftermath.startedMeanwhile(
      shown: shown, confirming: before, after: source.snapshot(refreshingOtherUsers: false))
    defer { left.map(\.key).forEach(stop) }
    #expect(result.ended == [key])
    #expect(left.map(\.executablePath) == [shown.ending.first?.process.executablePath])
    #expect(left.map(\.groupID) == [helper.pid])
    #expect(left.map(\.key).allSatisfy(Helper.isRunning))
  }

  @Test func `an identifier that no longer names the same process is never signalled`()
    async throws
  {
    let helper = try Helper.start("sleep")
    defer { helper.process.terminate() }
    let real = try key(of: helper)
    let stale = ProcessRecord.Key(pid: real.pid, startedAt: real.startedAt.addingTimeInterval(-60))

    let result = await terminator().end([stale])

    #expect(result.refused == [CleanupPlan.Refusal(process: stale, reason: .gone)])
    #expect(result.ended.isEmpty)
    #expect(helper.process.isRunning)
  }

  @Test func `the process doing the Cleanup refuses to end itself`() async throws {
    let me = try #require(source.record(for: getpid())).key

    let result = await terminator().end([me])

    #expect(result.refused == [CleanupPlan.Refusal(process: me, reason: .protected)])
  }
}

struct CleanupResultTests {
  @Test func `the outcome of a Cleanup counts what became of the processes`() {
    let key = ProcessRecord.Key(pid: 10, startedAt: Date(timeIntervalSince1970: 0))
    var result = CleanupResult()
    result.ended = [key, key, key]
    result.endedByForce = [key, key]
    result.survived = [key]
    result.refused = [CleanupPlan.Refusal(process: key, reason: .gone)]

    #expect(
      result.outcome == CleanupRequest.Outcome(ended: 3, endedByForce: 2, survived: 1, refused: 1))
  }

  @Test func `what goes on is what did not exit and what was left alone, and not who has ended`() {
    let keys = (100..<106).map { ProcessRecord.Key(pid: $0, startedAt: .distantPast) }
    var result = CleanupResult()
    result.ended = [keys[0]]
    result.endedByForce = [keys[1]]
    result.survived = [keys[2]]
    result.refused = zip(keys[3...], [.gone, .notAllowedHere, .zombie])
      .map { CleanupPlan.Refusal(process: $0, reason: $1) }

    #expect(result.left == [keys[2], keys[4]])
  }
}

struct SimulatorControlTests {
  @Test func `a simulator is shut down by its device identifier`() {
    nonisolated(unsafe) var commands: [[String]] = []
    let control = SimulatorControl { arguments in
      commands.append(arguments)
      return true
    }

    let done = control.shutDown(device: "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB")

    #expect(done)
    #expect(commands == [["simctl", "shutdown", "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"]])
  }

  @Test func `anything that is not a device identifier is refused without running a command`() {
    nonisolated(unsafe) var ran = false
    let control = SimulatorControl { _ in
      ran = true
      return true
    }

    #expect(!control.shutDown(device: "booted; rm -rf /"))
    #expect(!ran)
  }

  @Test func `Xcode's tool is run and says whether it did what it was asked for`() {
    // Asking the tool for its version or for something it does not know changes nothing.
    #expect(SimulatorControl.xcrun()(["--version"]))
    #expect(!SimulatorControl.xcrun()(["--no-such-option"]))
  }

  @Test func `one that hangs keeps nobody waiting for ever`() {
    let hanging = SimulatorControl.xcrun(
      at: URL(fileURLWithPath: "/bin/sleep"), limit: .milliseconds(200))
    let clock = ContinuousClock()
    let start = clock.now

    #expect(!hanging(["4"]))
    #expect(clock.now - start < .seconds(3))
  }

  @Test func `a failed shutdown is reported`() {
    let control = SimulatorControl { _ in false }

    #expect(!control.shutDown(device: "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"))
  }
}
