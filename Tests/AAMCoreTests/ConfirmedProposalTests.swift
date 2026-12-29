import AAMCore
import Foundation
import Testing

/// What a person agreed to by saying yes. A dialog can stay open for an hour, so the proposal is
/// made again then, and only what they saw and what still holds is ended.
struct ConfirmedProposalTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let tree = ProposalOfProcessTests.tree
  static let vite = ProposalOfProcessTests.vite
  static let ofVite = CleanupSubject.process(vite.key, withWhatItStarted: true)

  struct Ended: Error {}

  /// What a person agrees to when they say yes to what one look proposed while another one finds
  /// this. Nil when they have to be asked again.
  func confirmed(
    _ subject: CleanupSubject = ofVite, shown before: Scene, now: Scene
  ) throws -> CleanupProposal? {
    let shown = try #require(before.proposal(for: subject))
    let answer = now.look.proposer.confirm(shown, for: subject)
    if answer == .hasEnded { throw Ended() }
    return answer.confirmed
  }

  /// The findings of a look as a person has chosen them all.
  static func findings(of scene: Scene) -> CleanupSubject {
    .findings(scene.findings.map(FindingReference.init))
  }

  // MARK: What ends

  @Test func `what was shown ends when nothing has changed`() throws {
    let shown = try #require(Self.tree.proposal(for: Self.ofVite))

    #expect(try confirmed(shown: Self.tree, now: Self.tree) == shown)
  }

  @Test func `what has ended meanwhile is left out, and what has started is not added`() throws {
    let now = Self.tree.with {
      $0.processes.removeAll { $0.pid == 202 }
      $0.processes.append(.make(203, parent: 200, path: "/opt/bin/new", cwd: Scene.storefront))
    }

    let confirmed = try #require(try confirmed(shown: Self.tree, now: now))

    #expect(confirmed.signalled == [200, 201])
    #expect(confirmed.ending.map(\.process.pid) == [200, 201])
    #expect(confirmed.canProceed)
  }

  @Test func `another process with the number of one that was shown is left alone`() throws {
    let now = Self.tree.with {
      $0.processes.removeAll { $0.pid == 202 }
      $0.processes.append(
        .make(202, parent: 201, path: "/opt/bin/worker", cwd: Scene.storefront, startedAfter: 60))
    }

    #expect(try confirmed(shown: Self.tree, now: now)?.signalled == [200, 201])
  }

  @Test func `when nothing of it is left, there is nothing to end`() throws {
    let both = CleanupSubject.processes([ProposalOfProcessTests.worker.key, Self.vite.key])
    let shown = try #require(
      Self.tree.proposal(for: .processes([ProposalOfProcessTests.worker.key])))
    let now = Self.tree.with { $0.processes.removeAll { $0.pid == 202 } }

    #expect(now.look.proposer.confirm(shown, for: both) == .hasEnded)
  }

  @Test func `what turned out to be an application is asked, and never the other way round`() throws
  {
    // A script gets an icon in the Dock as soon as it opens a window.
    func script(inDock: Bool) -> Scene {
      Scene(processes: [
        .make(200, path: "/opt/bin/viewer", inDock: inDock),
        .make(201, parent: 200, path: "/opt/bin/worker"),
      ])
    }
    let subject = CleanupSubject.process(.init(pid: 200, startedAt: epoch), withWhatItStarted: true)

    let window = try #require(
      try confirmed(subject, shown: script(inDock: false), now: script(inDock: true)))

    #expect(window.applications.map(\.pid) == [200])
    #expect(window.targets.isEmpty)
    #expect(window.leftToApplications.map(\.pid) == [201])
    // A person was told that it is asked and may refuse, so it gets no signal before they know.
    #expect(try confirmed(subject, shown: script(inDock: true), now: script(inDock: false)) == nil)
  }

  /// It has the name of one that was shown, so a person is told nothing new about it.
  @Test func `a second instance of an application is not asked when nobody has seen it`() throws {
    func example(_ pid: Int32) -> [ProcessRecord] {
      [
        .make(pid, parent: 200, path: "/Applications/Example.app/Contents/MacOS/Example"),
        .make(pid + 1, parent: pid, path: "/opt/bin/worker"),
      ]
    }
    let before = Self.tree.with { $0.processes += example(210) }
    let now = before.with { $0.processes += example(220) }

    let confirmed = try #require(try confirmed(shown: before, now: now))

    #expect(confirmed.applications.map(\.pid) == [210])
    #expect(confirmed.leftToApplications.map(\.pid) == [211])
    #expect(Set(confirmed.ending.map(\.process.pid)) == [200, 201, 202, 210, 211])
  }

  @Test func `the machine of an application that has quit gets no power cut nobody agreed to`()
    throws
  {
    let docker = ProposalOfMachineTests.docker
    let alone = docker.with { $0.processes.removeAll { $0.pid != 200 } }
    let subject = CleanupSubject.process(
      ProposalOfMachineTests.machine.key, withWhatItStarted: true)

    let shown = try #require(docker.proposal(for: subject))

    #expect(alone.look.proposer.confirm(shown, for: subject) == .hasEnded)
  }

  @Test func `another way to end it has to be agreed to first`() throws {
    func scene(_ device: String) -> Scene {
      Scene(
        processes: [.make(200, path: Rules.simulator.executablePath)],
        inducedLoad: [
          InducedLoad(
            id: "simulator", kind: .simulator(device: device), title: "iOS Simulator",
            program: Program(name: "Simulator", recordedName: "Simulator"),
            processes: [.init(pid: 200, startedAt: epoch)])
        ])
    }
    let group = CleanupSubject.group("machine:simulator")

    #expect(try confirmed(group, shown: scene("A"), now: scene("A"))?.targets.count == 1)
    #expect(try confirmed(group, shown: scene("A"), now: scene("B")) == nil)
  }

  // MARK: What a person has to be asked about again

  struct Change: Sendable, CustomTestStringConvertible {
    let testDescription: String
    var subject = ofVite
    var before = tree
    let now: Scene

    init(
      _ what: String, _ subject: CleanupSubject = ofVite, before: Scene = tree,
      _ change: (inout Scene) -> Void
    ) {
      testDescription = what
      self.subject = subject
      self.before = before
      now = before.with(change)
    }
  }

  static let browser = tree.with { $0.processes.append(Scene.browser) }
  static let server = Scene.session(.idle, active: 5, Rules.server)
  static let ofServer = CleanupSubject.process(Rules.server.key, withWhatItStarted: true)
  static let left = Scene.leftBehind(Rules.left)
  static let service = ProposalOfEngineTests.service(.idle, .idle)
  static let ofService = CleanupSubject.process(Rules.opencode.key, withWhatItStarted: true)

  static func session(_ state: SessionState) -> Session {
    .make(
      "a", root: Scene.window, project: Scene.storefront, title: "Checkout redesign", state: state,
      lastActivity: Scene.ago(hours: 5), resume: "claude --resume a", markers: ["ID": ["a"]])
  }

  static let news: [Change] = [
    Change("somebody has connected to it", before: browser) {
      $0.sockets = .connecting([(70, 200)])
    },
    Change(
      "another program has connected to it",
      before: browser.with { $0.sockets = .connecting([(70, 200)]) }
    ) {
      $0.processes.append(.make(75, path: "/opt/bin/curl"))
      $0.sockets = .connecting([(70, 200), (75, 200)])
    },
    Change("somebody has opened a Session in it") {
      let window = ProcessRecord.make(210, parent: 201, path: "/opt/bin/codex")
      $0.processes.append(window)
      $0.sessions.append(.make("b", root: window, harness: .codex, title: "Rate limiter"))
    },
    Change(
      "somebody has opened a Session in what goes on",
      .process(vite.key, withWhatItStarted: false)
    ) {
      let window = ProcessRecord.make(210, parent: 201, path: "/opt/bin/codex")
      $0.processes.append(window)
      $0.sessions.append(.make("b", root: window, harness: .codex, title: "Rate limiter"))
    },
    Change("the Session has gone to work", .session(session(.idle).id), before: server) {
      $0.sessions = [session(.working)]
    },
    Change("the Session it belongs to has gone to work", ofServer, before: server) {
      $0.sessions = [session(.working)]
    },
    Change("the Session has a question by now", .session(session(.idle).id), before: server) {
      $0.sessions = [session(.waiting)]
    },
    Change("the server has gone to work") { $0.idle[201] = Rules.busy(minutes: 1) },
    Change(
      "what had done something works again",
      before: tree.with { $0.idle[200] = Rules.seen(minutes: 4) }
    ) { $0.idle[200] = Rules.busy(minutes: 1) },
    Change("a leftover has gone to work", findings(of: left), before: left) {
      $0.idle[200] = Rules.busy(minutes: 1)
    },
    Change("it is not Stale any more", findings(of: server), before: server) {
      $0.idle[200] = Rules.seen(minutes: 30)
    },
    Change("a person has chosen to keep it") { $0.kept = Rules.keeping(vite) },
    Change("it keeps the Mac awake by now") { $0.keepAwake = [200] },
    Change("nobody can tell any more who is connected to it") { $0.sockets = nil },
  ]

  @Test(arguments: news)
  func `whatever a person was not told stops it`(change: Change) throws {
    #expect(try confirmed(change.subject, shown: change.before, now: change.now) == nil)
    // Asked again, they can say yes.
    #expect(try confirmed(change.subject, shown: change.now, now: change.now)?.canProceed == true)
  }

  static let noNews: [Change] = [
    Change(
      "another window of the same browser",
      before: browser.with { $0.sockets = .connecting([(70, 200)]) }
    ) {
      $0.processes.append(.make(71, path: Scene.browser.executablePath))
      $0.sockets = .connecting([(70, 200), (71, 200)])
    },
    Change(
      "the browser has gone", before: browser.with { $0.sockets = .connecting([(70, 200)]) }
    ) { $0.sockets = SocketTable() },
    Change("time has passed", before: tree.with { $0.idle[200] = Rules.seen(minutes: 4) }) {
      $0.idle[200] = Rules.seen(minutes: 5)
    },
    Change("the work is over", before: tree.with { $0.idle[200] = Rules.busy(minutes: 1) }) {
      $0.idle[200] = Rules.seen(minutes: 3)
    },
    Change(
      "the Session is done with its work", .session(session(.idle).id),
      before: server.with { $0.sessions = [session(.working)] }
    ) {
      $0.sessions = [session(.idle)]
      $0.idle[200] = Rules.seen(minutes: 3)
    },
    Change(
      "the Session is done and a command of it works on", .session(session(.idle).id),
      before: server.with { $0.sessions = [session(.background)] }
    ) {
      $0.sessions = [session(.idle)]
      $0.idle[200] = Rules.busy(minutes: 3)
    },
    Change("a Session in the shared service has gone to work", ofService, before: service) {
      $0.sessions = ProposalOfEngineTests.service(.working, .waiting, .working).sessions
    },
    Change(
      "the first process of the finding has ended",
      findings(
        of: .leftBehind(
          Rules.left,
          .make(
            210, path: Rules.node, arguments: ["node", "jobs/import.mjs"], markers: Rules.ofGone))),
      before: .leftBehind(
        Rules.left,
        .make(210, path: Rules.node, arguments: ["node", "jobs/import.mjs"], markers: Rules.ofGone))
    ) { $0.processes.removeFirst() },
  ]

  @Test(arguments: noNews)
  func `what a person knows already does not stop it`(change: Change) throws {
    #expect(
      try confirmed(change.subject, shown: change.before, now: change.now)?.canProceed == true)
  }
}
