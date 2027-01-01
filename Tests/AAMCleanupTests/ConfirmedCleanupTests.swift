import AAMCore
import AAMPlatform
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup

/// What becomes of a click on the button of a Cleanup's dialog, from the look after it to the
/// report. Every process that ends here is one the test has started itself.
@Suite(.timeLimit(.minutes(1)))
struct ConfirmedCleanupTests {
  let scene: CleanupScene

  init() throws { scene = try CleanupScene() }

  /// What a person has asked for, with everything it has started.
  func subject(_ helper: RunningHelper) throws -> CleanupSubject {
    .process(try #require(helper.key), withWhatItStarted: true)
  }

  /// The report. Nil when nothing was carried out.
  func finished(_ confirmed: ConfirmedCleanup) -> CleanupReport? {
    if case .finished(let report) = confirmed { report } else { nil }
  }

  @Test func `what was shown ends, and the person learns what it came to`() async throws {
    let helper = try scene.start("tree")
    let child = try #require(try await helper.family(of: 1).first).key
    let parent = try #require(helper.key)
    let shown = try await scene.proposal(for: subject(helper))

    let confirmed = await scene.confirm(shown, for: try subject(helper))

    let report = try #require(finished(confirmed))
    #expect(!Helper.isRunning(parent) && !Helper.isRunning(child))
    #expect(report.outcome == .init(ended: 2, endedByForce: 0, survived: 0, refused: 0))
    #expect(report.things == 1)
    #expect(report.startedMeanwhile.isEmpty)
    // Only macOS knows who is connected with whom, so it is asked before anything ends.
    #expect(scene.details.withLock(\.self) == [.sockets, []])
    // Of the look after the click, and neither of the dialog's own nor of the one when it is over.
    #expect(report.usedBefore == OwnMac.used(at: 1))
  }

  /// A shell does that which has put something into the background.
  @Test func `what was on show ends, although what started it has ended by itself`() async throws {
    let program = URL(fileURLWithPath: scene.mac.program)
    let helper = try Helper.start("run", program.path, from: program)
    let below = try await helper.family(of: 2).map(\.key)
    let shown = try await scene.proposal(for: subject(helper))
    #expect(shown.ending.map(\.id).suffix(2) == below)
    let subject = try subject(helper)
    _ = Helper.signal(below[0].pid, SIGTERM)
    #expect(await Signals.waitForExit(of: [below[0]], upTo: .seconds(2)).isEmpty)
    #expect(Helper.isRunning(below[1]))

    let report = try #require(finished(await scene.confirm(shown, for: subject)))

    #expect(!Helper.isRunning(below[1]))
    #expect(report.outcome.survived == 0 && report.outcome.refused == 0)
    #expect(report.things == 1)
    #expect(report.startedMeanwhile.isEmpty)
  }

  @Test func `something new makes it ask again, and nothing ends`() async throws {
    let helper = try scene.start("sleep")
    let key = try #require(helper.key)
    let shown = try await scene.proposal(for: subject(helper))
    try scene.store.keep([Kept(key: key, name: "worker", since: .now)])

    let confirmed = await scene.confirm(shown, for: try subject(helper))

    guard case .asksAgain(let proposal) = confirmed else {
      Issue.record("It does not ask again.")
      return
    }
    #expect(Helper.isRunning(key))
    #expect(proposal.sentences.contains("You chose to keep worker."))
    #expect(proposal.ending.map(\.id) == [key])
    #expect(scene.details.withLock(\.self) == [.sockets])
  }

  @Test func `when everything has ended meanwhile, that is all there is to say`() async throws {
    let helper = try scene.start("sleep")
    let subject = try subject(helper)
    let shown = try await scene.proposal(for: subject)
    helper.process.terminate()
    await helper.exit()

    #expect(await scene.confirm(shown, for: subject) == .hasEnded)
    #expect(scene.details.withLock(\.self) == [.sockets])
  }

  @Test func `a child that was started since the dialog goes on, and is told`() async throws {
    // It has just started, so the dialog says that it works. That it does is nothing new then.
    _ = await scene.look()
    let helper = try scene.startStarter()
    let parent = try await scene.key(helper.pid)
    let subject = CleanupSubject.process(parent, withWhatItStarted: true)
    let shown = try await scene.proposal(for: subject)
    let child = try await scene.key(helper.work())

    let confirmed = await scene.confirm(shown, for: subject)

    let report = try #require(finished(confirmed))
    #expect(!Helper.isRunning(parent))
    #expect(Helper.isRunning(child))
    #expect(report.outcome == .init(ended: 1, endedByForce: 0, survived: 0, refused: 0))
    #expect(report.startedMeanwhile.map(\.id) == [child])
  }

  /// It may be what the program does to end cleanly.
  @Test func `what a process starts when it is asked to end goes on, and is told`() async throws {
    let helper = try scene.start("tidy-up")
    try await helper.untilItListens(\.ignoresPoliteRequest)
    let shown = try await scene.proposal(for: subject(helper))

    let confirmed = await scene.confirm(shown, for: try subject(helper))

    let report = try #require(finished(confirmed))
    #expect(report.outcome.ended == 1)
    #expect(report.startedMeanwhile.map(\.name) == ["worker"])
    #expect(report.startedMeanwhile.map(\.id).allSatisfy(Helper.isRunning))
  }

  @Test func `a Cleanup request that was approved is done`() async throws {
    let helper = try scene.start("sleep")
    let request = CleanupRequest(
      id: "1a2b3c4d", createdAt: .now, requester: nil, reason: "It is done.",
      targets: [try #require(helper.key)])
    let subject = CleanupSubject.request(request.id)
    let shown = try await scene.proposal(for: subject, requests: [request])

    let confirmed = await scene.confirm(shown, for: subject, requests: [request])

    let answered = try #require(finished(confirmed)?.request)
    #expect(answered.id == request.id)
    #expect(answered.status == .done)
    #expect(answered.outcome == .init(ended: 1, endedByForce: 0, survived: 0, refused: 0))
  }

  /// What a person was told is not what happens to it here, so they have to hear of it.
  @Test func `what may not be ended after all is told as left alone`() async throws {
    let helper = try scene.start("sleep")
    let key = try #require(helper.key)
    let shown = try await scene.proposal(for: subject(helper))

    let confirmed = await scene.confirm(
      shown, for: try subject(helper), by: scene.control(onlyEnd: "/opt/bin/not-there"))

    #expect(Helper.isRunning(key))
    #expect(
      finished(confirmed)?.outcome == .init(ended: 0, endedByForce: 0, survived: 0, refused: 1))
  }

  /// Between the look and the signal there is a moment as well.
  @Test func `what has ended by itself before it was asked to is nobody's merit`() async throws {
    let helper = try scene.start("sleep")
    let shown = try await scene.proposal(for: subject(helper))

    #expect(
      await scene.confirm(shown, for: try subject(helper), by: Late(scene.control(), helper))
        == .hasEnded)
  }

  // MARK: Simulators

  /// The tool of Xcode does not say who has ended, so the look after it does.
  @Test func `a simulator is shut down by its own tool, and nothing of it gets a signal`()
    async throws
  {
    let helper = try scene.start("sleep")
    let key = try #require(helper.key)
    scene.mac.becomeSimulator()
    let subject = CleanupSubject.group("machine:simulator")
    let shown = try await scene.proposal(for: subject)
    let xcode = Xcode(helper)

    let confirmed = await scene.confirm(shown, for: subject, by: xcode)

    #expect(xcode.asked.withLock(\.self) == [OwnMac.device])
    let report = try #require(finished(confirmed))
    #expect(report.outcome == .init(ended: 1, endedByForce: 0, survived: 0, refused: 0))
    #expect(!Helper.isRunning(key))
    #expect(report.text?.hasPrefix("The simulator was shut down. It held ") == true)
  }
}

/// The processes of a Mac on which something else happens than the app has asked for. Whatever a
/// test does not expect ends nothing.
private protocol UnexpectedControl: ProcessControl {}

extension UnexpectedControl {
  func carryOut(_ confirmed: CleanupProposal) async -> CleanupResult {
    Issue.record("Processes were to end.")
    return CleanupResult()
  }

  func end(_ processes: [ProcessRecord.Key], byForce: Bool) async -> CleanupResult {
    Issue.record("Processes were to end.")
    return CleanupResult()
  }

  func shutDownSimulator(device: String) async -> Bool {
    Issue.record("A simulator was to be shut down.")
    return false
  }

  func slowDown(_ slowdown: Slowdown, from look: Snapshot, store: Store?) async -> Slowdown? { nil }
  func followUp(on sample: Sample, of sampler: Sampler) async {}
  func endAllSlowdowns(with sampler: Sampler) async -> Bool { true }
}

/// The helper ends by itself just before it is asked to.
private struct Late: UnexpectedControl {
  let control: SystemControl
  let helper: RunningHelper

  init(_ control: SystemControl, _ helper: RunningHelper) {
    self.control = control
    self.helper = helper
  }

  func carryOut(_ confirmed: CleanupProposal) async -> CleanupResult {
    helper.process.terminate()
    await helper.exit()
    return await control.carryOut(confirmed)
  }
}

/// Shuts down the simulator that is played by a helper.
private final class Xcode: UnexpectedControl {
  let helper: RunningHelper
  /// The devices that were to be shut down.
  let asked = Mutex<[String]>([])

  init(_ helper: RunningHelper) { self.helper = helper }

  func shutDownSimulator(device: String) async -> Bool {
    asked.withLock { $0.append(device) }
    helper.process.terminate()
    await helper.exit()
    return true
  }
}
