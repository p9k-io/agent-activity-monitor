import AAMCore
import Foundation
import Testing

/// What the dialog of a Cleanup puts first: what matters most, and what has changed while it was
/// open.
struct CleanupDialogNewsTests {
  typealias Scene = VerdictScene
  typealias Flows = CleanupFlowTests

  static let connected = "Example Browser is connected to it."

  /// A dialog about `before` in which the click on the button has found `now`.
  static func flow(
    _ before: Scene = Flows.tree, now: Scene, for subject: CleanupSubject = Flows.subject
  ) throws -> CleanupFlow {
    var flow = CleanupFlow(subject: subject, proposal: before.proposal(for: subject))
    _ = flow.start()
    flow.askAgain(about: try #require(now.proposal(for: subject)))
    return flow
  }

  // MARK: The sentences

  @Test func `a sentence is new as long as nobody has had a chance to read it`() throws {
    let before = Flows.tree.with { $0.keepAwake = [200] }
    let now = Flows.changed.with { $0.keepAwake = [200] }

    let opened = CleanupFlow(subject: Flows.subject, proposal: now.proposal(for: Flows.subject))
    let changed = try Self.flow(before, now: now)

    #expect(opened.sentences.map(\.text) == [Self.connected, "It keeps this Mac awake."])
    #expect(opened.sentences.map(\.isNew) == [false, false])
    #expect(changed.sentences.map(\.text) == opened.sentences.map(\.text))
    #expect(changed.sentences.map(\.isNew) == [true, false])
  }

  /// More than three Sessions share a sentence, and each of them is a caution of its own.
  @Test func `one sentence for many is told once, and is new when one of them is`() throws {
    func inside(_ values: [String]) -> Scene {
      let windows = values.enumerated().map { place, _ in
        ProcessRecord.make(
          100 + Int32(place), parent: 200, path: "/opt/bin/claude", cwd: Scene.storefront)
      }
      return Scene(
        processes: [ProposalOfProcessTests.vite] + windows,
        sessions: zip(values, windows).map {
          .make($0, root: $1, project: Scene.storefront, title: "Session \($0)")
        })
    }

    let flow = try Self.flow(inside(["a", "b", "c", "d"]), now: inside(["a", "b", "c", "d", "e"]))

    #expect(
      flow.sentences.map(\.text) == [
        "5 Sessions run in it and end with it: \"Session a\", \"Session b\", \"Session c\" and 2 "
          + "more."
      ])
    #expect(flow.sentences.map(\.isNew) == [true])
  }

  @Test func `the command that stops a machine is with the sentence that announces it`() throws {
    let scene = ProposalOfMachineTests.colima.with {
      $0.processes.append(Scene.browser)
      $0.sockets = .connecting([(70, 200)])
    }
    let flow = CleanupFlow(
      subject: .process(BelongingTests.machine.key, withWhatItStarted: true),
      proposal: scene.proposal(ending: 200))

    #expect(
      flow.sentences.map(\.text)
        == [Self.connected, ProposalOfMachineTests.powerCutWithCommand.text])
    #expect(flow.sentences.map(\.command) == [nil, "colima stop"])
  }

  // MARK: What stays in view

  /// Each of these is one line, and they come in this order.
  static let many = Flows.tree.with {
    $0.processes.append(Scene.browser)
    $0.sockets = .connecting([(70, 200)])
    $0.kept = [
      Kept(key: ProposalOfProcessTests.vite.key, name: "vite", since: Scene.now)
    ]
    $0.keepAwake = [201]
    $0.mayRunMachines = [202]
  }

  static let machine = "A virtual machine may run in worker. If one does, everything in it stops."

  @Test func `as long as there are few, every sentence stays in view`() throws {
    let flow = CleanupFlow(
      subject: Flows.subject, proposal: Self.many.proposal(for: Flows.subject))
    #expect(
      flow.sentences.map(\.text) == [
        Self.connected, "You chose to keep vite.", Self.machine, "It keeps this Mac awake.",
      ])

    let parts = flow.sentences(inView: 4, of: 80)

    #expect(parts.inView == flow.sentences)
    #expect(parts.scrolling.isEmpty)
  }

  @Test func `of many the first ones stay, and none is lost`() throws {
    let flow = CleanupFlow(
      subject: Flows.subject, proposal: Self.many.proposal(for: Flows.subject))

    let two = flow.sentences(inView: 2, of: 80)
    #expect(two.inView.map(\.text) == [Self.connected, "You chose to keep vite."])
    #expect(two.scrolling.map(\.text) == [Self.machine, "It keeps this Mac awake."])

    // The third one takes two lines here. What comes after it does not go before it.
    let narrow = flow.sentences(inView: 3, of: 50)
    #expect(narrow.inView == two.inView)
    #expect(narrow.scrolling == two.scrolling)
  }

  @Test func `the first sentence stays in view however long it is`() throws {
    let flow = CleanupFlow(
      subject: Flows.subject, proposal: Self.many.proposal(for: Flows.subject))

    #expect(flow.sentences(inView: 1, of: 10).inView.map(\.text) == [Self.connected])
  }

  /// A person has read the others, and may not know that there is more to see further down.
  @Test func `what is new stays in view before anything else does`() throws {
    let before = Self.many.with { $0.keepAwake = [] }
    let flow = try Self.flow(before, now: Self.many)

    let parts = flow.sentences(inView: 2, of: 80)

    #expect(parts.inView.map(\.text) == [Self.connected, "It keeps this Mac awake."])
    #expect(parts.inView.map(\.isNew) == [false, true])
    #expect(parts.scrolling.map(\.text) == ["You chose to keep vite.", Self.machine])
  }

  @Test func `a command takes up room as well`() throws {
    let scene = ProposalOfMachineTests.colima.with { $0.keepAwake = [200] }
    let flow = CleanupFlow(
      subject: .process(BelongingTests.machine.key, withWhatItStarted: true),
      proposal: scene.proposal(ending: 200))

    #expect(flow.sentences(inView: 4, of: 200).scrolling.isEmpty)
    #expect(
      flow.sentences(inView: 3, of: 200).scrolling.map(\.text) == ["It keeps this Mac awake."])
  }

  // MARK: The list

  @Test func `a process nobody has seen is marked in the list, and named above it`() throws {
    let flow = try Self.flow(now: Flows.changed)

    #expect(flow.rows.filter(\.isNew).map(\.name) == ["new"])
    #expect(flow.newProcessesText == "1 process is new: new.")
  }

  @Test func `of many new ones only a few are named, and each name once`() throws {
    func text(_ names: String...) throws -> String? {
      let new = names.enumerated().map { place, name in
        ProcessRecord.make(300 + Int32(place), parent: 200, path: "/opt/bin/\(name)")
      }
      return try Self.flow(
        now: Flows.tree.with {
          $0.processes += new
          $0.keepAwake = [200]
        }
      ).newProcessesText
    }

    #expect(try text("a1", "b2", "a1") == "3 processes are new: a1 and b2.")
    #expect(try text("a1", "b2", "c3", "d4", "e5") == "5 processes are new: a1, b2, c3 and 2 more.")
    #expect(try text() == nil)
  }

  @Test func `in a dialog that has just opened nothing is new`() {
    let flow = CleanupFlow(
      subject: Flows.subject, proposal: Flows.changed.proposal(for: Flows.subject))

    #expect(flow.newProcessesText == nil)
    #expect(flow.rows.allSatisfy { !$0.isNew })
  }

  // MARK: For whoever cannot see it

  @Test func `whoever cannot see the dialog hears what has changed`() throws {
    var flow = CleanupFlow(
      subject: Flows.subject, proposal: Flows.tree.proposal(for: Flows.subject))
    #expect(flow.announcement == nil)

    _ = flow.start()
    #expect(flow.announcement == nil)

    flow.askAgain(about: try #require(Flows.changed.proposal(for: Flows.subject)))
    let heard =
      "This changed while the dialog was open. Example Browser is connected to it. "
      + "1 process is new: new."
    #expect(flow.announcement == heard)

    // That the button works again is no news.
    flow.unlock()
    #expect(flow.announcement == heard)
  }

  /// The button is gone, and nothing else would tell why.
  @Test func `they hear why it cannot be ended any more`() throws {
    let staying = Flows.tree.with { $0.protected = [200, 201, 202] }
    let finding = CleanupSubject.findings([
      FindingReference(
        kind: .idleDevServer, title: "vite", processes: [ProposalOfProcessTests.vite.key])
    ])

    #expect(
      try Self.flow(now: staying).announcement
        == "This changed while the dialog was open. Agent Activity Monitor runs in it.")
    // The message of a finding says why it is Stale.
    let flow = try Self.flow(now: staying, for: finding)
    #expect(flow.proposal?.canProceed == false)
    #expect(flow.announcement?.hasSuffix(" Nothing of it can be ended.") == true)
  }

  @Test func `they hear what became of it, and not the figures that follow`() throws {
    var flow = CleanupFlow(
      subject: Flows.subject, proposal: Flows.tree.proposal(for: Flows.subject))
    var report = try CleanupReportTests.report(
      meanwhile: [CleanupReportTests.new(210, "node")])
    flow.finish(with: report)

    let heard =
      "2 things are gone: 4 processes exited. They held 412 MB. "
      + "1 process they started meanwhile is still running: node."
    #expect(flow.announcement == heard)

    report.usedAfter = 44 << 30
    flow.finish(with: report)
    #expect(flow.announcement == heard)

    flow.markEnded()
    #expect(flow.announcement == "It has ended already.")
  }

  @Test func `they hear of an application that stays, and of its end`() throws {
    var flow = CleanupFlow(
      subject: Flows.subject, proposal: Flows.tree.proposal(for: Flows.subject))
    var report = try CleanupReportTests.report(
      ending: [70], in: CleanupReportOfOthersTests.withBrowser, staying: [70, 71])
    flow.finish(with: report)
    #expect(flow.announcement == CleanupReportOfOthersTests.stays)

    report.follow(Snapshot(takenAt: Scene.now + 8, processes: [Scene.terminal]))
    flow.finish(with: report)
    #expect(flow.announcement == "Example Browser has quit. It held 512 MB.")
  }
}
