import AAMCore
import Foundation
import Testing

/// What a click on the button of the dialog leads to. By then the dialog may have been open for an
/// hour.
struct CleanupConfirmationTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let tree = ProposalOfProcessTests.tree
  static let ofVite = CleanupSubject.process(
    ProposalOfProcessTests.vite.key, withWhatItStarted: true)

  /// - Parameters:
  ///   - before: What there was when the dialog was made.
  ///   - now: What the look after the click finds.
  func confirm(
    _ subject: CleanupSubject = ofVite, shown before: Scene = tree, now: Scene
  ) throws -> CleanupConfirmation {
    let shown = try #require(before.proposal(for: subject))
    return now.look.proposer.confirm(shown, for: subject)
  }

  @Test func `what was shown and still runs is carried out`() throws {
    let now = Self.tree.with { $0.processes.removeAll { $0.pid == 201 } }
    let shown = try #require(Self.tree.proposal(for: Self.ofVite))
    let confirmed = try #require(now.proposal(for: Self.ofVite)?.confirmed(as: shown))

    #expect(confirmed.signalled == [200])
    #expect(try confirm(now: now) == .goesAhead(confirmed))
  }

  @Test func `a person is asked again when there is something they were not told`() throws {
    let now = Self.tree.with {
      $0.processes.append(Scene.browser)
      $0.sockets = .connecting([(70, 200)])
    }

    let proposal = try #require(now.proposal(for: Self.ofVite))
    #expect(proposal.keys == ["client:Example Browser"])
    #expect(try confirm(now: now) == .asksAgain(proposal))
  }

  /// A click that only does nothing would look broken.
  @Test func `what still runs and may not be ended any more is shown with the reason`() throws {
    // The app was started from it meanwhile.
    let now = Self.tree.with { $0.protected = [200] }

    let proposal = try #require(now.proposal(for: Self.ofVite))
    #expect(!proposal.canProceed)
    #expect(proposal.message == "Agent Activity Monitor runs in it.")
    #expect(try confirm(now: now) == .asksAgain(proposal))
  }

  @Test func `a person who was told that something is only asked is asked before it gets a signal`()
    throws
  {
    func script(inDock: Bool) -> Scene {
      Scene(processes: [.make(200, path: "/opt/bin/viewer", inDock: inDock)])
    }
    let subject = CleanupSubject.process(.init(pid: 200, startedAt: epoch), withWhatItStarted: true)
    let now = try #require(script(inDock: false).proposal(for: subject))

    #expect(
      try confirm(subject, shown: script(inDock: true), now: script(inDock: false))
        == .asksAgain(now))
  }

  // MARK: Nothing of it runs any more

  @Test func `when everything has ended there is nothing to do`() throws {
    let other = ProcessRecord.make(300, path: "/opt/bin/other")
    #expect(try confirm(now: Scene(processes: [other])) == .hasEnded)

    let collected = Self.tree.with {
      $0.processes = [200, 201, 202].map { .make($0, path: "/opt/bin/node", zombie: true) }
    }
    #expect(try confirm(now: collected) == .hasEnded)

    let reused = Self.tree.with {
      $0.processes = [200, 201, 202].map { .make($0, path: "/opt/bin/node", startedAfter: 60) }
    }
    #expect(try confirm(now: reused) == .hasEnded)
  }

  /// Nobody has seen it, and nobody has asked for it. macOS may even give it the same number.
  @Test(arguments: [400, 200] as [Int32])
  func `another one that has taken its place is not proposed instead`(pid: Int32) throws {
    let shown = try #require(Self.tree.look.groups.first { $0.processes.contains(Self.key(200)) })
    let again = Scene.leftBehind(
      .make(
        pid, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"], cwd: Scene.storefront,
        startedAfter: 60))

    let group = CleanupSubject.group(shown.id)
    #expect(again.proposal(for: group)?.signalled == [pid])
    #expect(try confirm(group, now: again) == .hasEnded)
  }

  static func key(_ pid: Int32) -> ProcessRecord.Key { .init(pid: pid, startedAt: epoch) }

  // MARK: What was asked for is gone, and some of what was shown is not

  /// Whoever has said yes to a list has said yes to all of it.
  @Test func `the rest of a Session that has closed by itself ends`() throws {
    let open = Scene.session(.idle, active: 5, Rules.server)
    let closed = open.with {
      $0.sessions = []
      $0.processes = [Scene.terminal, Scene.shell]
      $0.processes.append(
        .make(200, path: Rules.node, arguments: Rules.dev, cwd: Scene.storefront))
    }
    let subject = CleanupSubject.session(open.id("a"))
    #expect(closed.proposal(for: subject) == nil)

    guard case .goesAhead(let confirmed) = try confirm(subject, shown: open, now: closed) else {
      Issue.record("It does not go ahead.")
      return
    }
    #expect(confirmed.signalled == [200])
  }

  @Test func `what a person chose still ends when another one of the same name has started`() throws
  {
    let group = try #require(Self.tree.look.groups.first { $0.processes.contains(Self.key(200)) })
    let subject = CleanupSubject.group(group.id)
    let now = Self.tree.with {
      $0.processes.append(
        .make(
          400, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"], cwd: Scene.storefront))
    }
    // Two that have nothing to do with each other: nobody can tell which one is meant.
    #expect(now.proposal(for: subject) == nil)

    guard case .goesAhead(let confirmed) = try confirm(subject, now: now) else {
      Issue.record("It does not go ahead.")
      return
    }
    #expect(confirmed.signalled == [200, 201, 202])
  }
}
