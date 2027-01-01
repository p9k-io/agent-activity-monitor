import AAMCore
import Foundation
import Testing

/// A Cleanup from the moment a person asks for it until they have read what became of it.
struct CleanupFlowTests {
  typealias Scene = VerdictScene

  static let tree = ProposalOfProcessTests.tree
  static let subject = CleanupConfirmationTests.ofVite

  /// The same with a client and a process nobody has seen.
  static let changed = tree.with {
    $0.processes += [
      Scene.browser, .make(203, parent: 200, path: "/opt/bin/new", cwd: Scene.storefront),
    ]
    $0.sockets = .connecting([(70, 200)])
  }

  func flow(_ scene: Scene = tree) -> CleanupFlow {
    CleanupFlow(subject: Self.subject, proposal: scene.proposal(for: Self.subject))
  }

  // MARK: Before anything happens

  @Test func `a person is shown what would end, and can say yes once`() throws {
    var flow = flow()
    #expect(flow.stage == .proposed)
    #expect(flow.canConfirm)
    #expect(!flow.hasChanged)

    #expect(flow.start() == Self.tree.proposal(for: Self.subject))

    #expect(flow.stage == .running)
    #expect(!flow.canConfirm)
    // The second click of a double click.
    #expect(flow.start() == nil)
  }

  @Test func `nobody can say yes to what cannot be ended`() {
    var flow = flow(Self.tree.with { $0.protected = [200, 201, 202] })

    #expect(flow.stage == .proposed)
    #expect(!flow.canConfirm)
    #expect(flow.start() == nil)
    #expect(flow.stage == .proposed)
  }

  @Test func `what is gone at the first click is told as ended`() {
    var flow = flow(Scene(processes: [Scene.browser]))

    #expect(flow.proposal == nil)
    #expect(flow.stage == .hasEnded)
    #expect(flow.start() == nil)
    #expect(CleanupFlow.endedText == "It has ended already.")
  }

  /// A request names its processes for good, so it can be shown after all of them have ended.
  @Test func `a request about nothing that runs is told as ended, and still says whose it was`()
    throws
  {
    let request = CleanupReportOfOthersTests.asked
    let gone = Scene(processes: [Scene.browser], requests: [request])
    // Nobody has asked yet how it ended, so macOS still lists it.
    let uncollected = Scene(
      processes: [.make(200, path: "/opt/bin/node", zombie: true)], requests: [request])
    let half = Self.tree.with {
      $0.requests = [request]
      $0.protected = [200]
    }
    let subject = CleanupSubject.request(request.id)

    for scene in [gone, uncollected] {
      let flow = CleanupFlow(subject: subject, proposal: scene.proposal(for: subject))
      #expect(flow.stage == .hasEnded)
      #expect(flow.proposal?.request == request)
      // Nobody has to decide about it any more.
      #expect(flow.settledRequest(at: Scene.now) == request.done(at: Scene.now, with: nil))
    }
    // This one still runs, and the dialog says why it stays.
    let flow = CleanupFlow(subject: subject, proposal: half.proposal(for: subject))
    #expect(flow.stage == .proposed)
    #expect(flow.settledRequest(at: Scene.now) == nil)
  }

  // MARK: Something has changed

  @Test func `when something has changed a person sees what is new, and it is the same dialog`()
    throws
  {
    var flow = flow()
    let id = flow.id
    let before = flow.start()
    let now = try #require(Self.changed.proposal(for: Self.subject))

    flow.askAgain(about: now)

    #expect(flow.id == id)
    #expect(flow.stage == .proposed)
    #expect(flow.hasChanged)
    #expect(flow.before == before)
    #expect(flow.proposal == now)
    #expect(now.cautions.filter(flow.isNew).map(\.key) == ["client:Example Browser"])
    #expect(now.ending.filter(flow.isNew).map(\.process.pid) == [203])
    #expect(CleanupFlow.changedText == "This changed while the dialog was open.")
  }

  /// The person was told that it works, and they have agreed to that.
  @Test func `a caution that only has other words is not new`() throws {
    let before = Self.tree.with { $0.idle[201] = VerdictRulesTests.busy(minutes: 1) }
    let now = try #require(
      before.with { $0.idle[200] = VerdictRulesTests.busy(minutes: 1) }
        .proposal(for: Self.subject))
    var flow = flow(before)
    let shown = flow.start()

    flow.askAgain(about: now)

    #expect(shown?.sentences == ["esbuild is working right now."])
    #expect(now.sentences == ["vite and esbuild are working right now."])
    #expect(now.cautions.filter(flow.isNew).isEmpty)
  }

  @Test func `nothing is new in a dialog that has just opened`() throws {
    let flow = flow(Self.changed)
    let proposal = try #require(flow.proposal)

    #expect(proposal.cautions.filter(flow.isNew).isEmpty)
    #expect(proposal.ending.filter(flow.isNew).isEmpty)
  }

  /// A second click may have been on its way already, and nobody has read any of it yet.
  @Test func `the button does nothing until there was time to read`() throws {
    var flow = flow()
    _ = flow.start()
    flow.askAgain(about: try #require(Self.changed.proposal(for: Self.subject)))

    #expect(flow.isLocked)
    #expect(!flow.canConfirm)
    #expect(flow.start() == nil)
    #expect(flow.stage == .proposed)

    flow.unlock()

    #expect(flow.canConfirm)
    #expect(flow.start() == Self.changed.proposal(for: Self.subject))
  }

  @Test func `asked once more, only what is new since then is told as new`() throws {
    var flow = flow()
    let first = try #require(Self.changed.proposal(for: Self.subject))
    let second = try #require(
      Self.changed.with { $0.keepAwake = [200] }.proposal(for: Self.subject))

    _ = flow.start()
    flow.askAgain(about: first)
    flow.unlock()
    _ = flow.start()
    flow.askAgain(about: second)

    #expect(second.cautions.filter(flow.isNew).map(\.key) == ["awake"])
    #expect(second.ending.filter(flow.isNew).isEmpty)
    #expect(flow.isLocked)
  }

  // MARK: It is over

  @Test func `what became of it is on show, and nobody can say yes again`() throws {
    var flow = flow()
    let report = try CleanupReportTests.report()
    _ = flow.start()

    flow.finish(with: report)

    #expect(flow.stage == .finished(report))
    #expect(flow.report == report)
    #expect(flow.start() == nil)
  }

  /// It can still quit once the person has answered it, and that may be an hour later.
  @Test func `what is on show goes on telling who still runs`() throws {
    var flow = flow()
    _ = flow.start()
    flow.finish(
      with: try CleanupReportTests.report(
        ending: [70], in: CleanupReportOfOthersTests.withBrowser, staying: [70, 71]))

    flow.follow(Snapshot(takenAt: Scene.now + 3600, processes: [Scene.terminal]))

    #expect(flow.report?.applications.map(\.hasQuit) == [true])
  }

  @Test func `until it is over nothing is told about who runs`() {
    var flow = flow()
    let before = flow

    flow.follow(Snapshot(takenAt: Scene.now + 5, processes: [Scene.terminal]))

    #expect(flow == before)
  }

  /// Whatever ends meanwhile counts for this Cleanup and for no other one.
  @Test func `what a person has said yes to is under way until that is over`() throws {
    var flow = flow()
    #expect(flow.underWay.isEmpty)

    _ = flow.start()
    #expect(flow.underWay == Set(Self.tree.processes.map(\.key)))

    flow.finish(with: try CleanupReportTests.report())
    #expect(flow.underWay.isEmpty)
  }

  @Test func `everything may have ended while a person was reading`() {
    var flow = flow()
    _ = flow.start()

    flow.markEnded()

    #expect(flow.stage == .hasEnded)
    #expect(flow.report == nil)
    #expect(flow.start() == nil)
  }
}
