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
    let now = Self.tree.with { $0.processes.removeAll { $0.pid == 202 } }

    #expect(try confirm(now: now).confirmed?.signalled == [200, 201])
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
    // Nor does anything else of it end, wherever that hangs by now.
    let handedOver = Self.orphaned.with { $0.protected = [200] }
    #expect(try confirm(now: handedOver).askedAgain?.canProceed == false)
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

  /// It works for others as well, and nobody could tell when the dialog was made.
  @Test func `what turned out to be an engine is not ended with the rest`() throws {
    let now = Scene(processes: [Rules.pm2]).serving(0, below: 60)
    let subject = CleanupSubject.process(Rules.pm2.key, withWhatItStarted: true)
    let shown = try #require(now.with { $0.engines = [] }.proposal(for: subject))
    #expect(shown.signalled == [60, 300])

    #expect(now.look.proposer.confirm(shown, for: subject).askedAgain?.signalled == [60])
  }

  // MARK: What started it has ended, and it goes on

  /// macOS has given the worker to launchd, so nothing a person has asked for leads to it any more.
  static let orphaned = tree.with {
    $0.processes = [
      ProposalOfProcessTests.vite, .make(202, path: "/opt/bin/worker", cwd: Scene.storefront),
    ]
  }

  /// Every way to a dialog that shows the server with both processes below it.
  static let ways: [CleanupSubject] = [
    ofVite, .processes([key(200)]), .request("r1"), ConfirmedProposalTests.findings(of: tree),
    .group(tree.look.groups.first { $0.processes.contains(key(200)) }!.id),
  ]

  static func asking(_ scene: Scene) -> Scene {
    scene.with {
      $0.requests = [
        CleanupRequest(
          id: "r1", createdAt: Scene.now, requester: nil, reason: "", targets: [key(200)])
      ]
    }
  }

  @Test(arguments: ways)
  func `what was on show and still runs ends, although what started it has ended`(
    subject: CleanupSubject
  ) throws {
    let answer = try confirm(
      subject, shown: Self.asking(Self.tree), now: Self.asking(Self.orphaned))

    let confirmed = try #require(answer.confirmed)
    #expect(Set(confirmed.signalled) == [200, 202])
    // To a person it is still one thing.
    #expect(confirmed.things.map { Set($0.map(\.pid)) } == [[200, 202]])
  }

  @Test func `what was to go on does so, whatever has become of the rest`() throws {
    let alone = CleanupSubject.process(Self.key(200), withWhatItStarted: false)

    #expect(try confirm(alone, now: Self.orphaned).confirmed?.signalled == [200])
  }

  /// By now it runs as root, so it is left alone with everything below it.
  @Test func `whoever has read that something ends is asked again when it goes on`() throws {
    let now = Self.tree.with {
      $0.processes[1] = .make(201, parent: 200, path: "/opt/bin/esbuild", user: 0)
    }

    let again = try #require(try confirm(now: now).askedAgain)

    #expect(again.signalled == [200])
    #expect(now.look.proposer.confirm(again, for: Self.ofVite).confirmed?.signalled == [200])
  }

  /// What is new is on show by then, and whatever is told about the rest has to be known again.
  @Test func `whoever has read what is new is not asked a third time`() throws {
    let before = Scene.leftBehind(ProposalOfProcessTests.vite, ProposalOfProcessTests.esbuild)
    let now = Scene.leftBehind(
      .make(201, path: "/opt/bin/esbuild", cwd: Scene.storefront),
      .make(203, parent: 201, path: "/opt/bin/worker", cwd: Scene.storefront)
    ).with { $0.idle[201] = Rules.seen(minutes: 4) }

    let again = try #require(try confirm(shown: before, now: now).askedAgain)

    #expect(again.signalled == [201, 203])
    #expect(now.look.proposer.confirm(again, for: Self.ofVite).confirmed?.signalled == [201, 203])
  }

  /// Nobody has collected it yet, so a machine it has looked after is still given to it.
  @Test(arguments: [
    (CleanupSubject.process(key(200), withWhatItStarted: true), [201]),
    (.processes([key(200), key(300)]), [201, 300]),
  ])
  func `what hangs below one that has ended ends all the same`(
    subject: CleanupSubject, signalled: [Int32]
  ) throws {
    func scene(hasEnded: Bool) -> Scene {
      Scene(
        processes: [
          .make(200, path: "/opt/bin/tool", zombie: hasEnded), .make(201, path: "/opt/bin/worker"),
          .make(300, path: "/opt/bin/other"),
        ], parents: [201: 200])
    }

    let answer = try confirm(subject, shown: scene(hasEnded: false), now: scene(hasEnded: true))

    #expect((answer.confirmed?.signalled).map(Set.init) == Set(signalled))
  }

  @Test func `whoever is asked again still reads who was left alone`() throws {
    let helper = ProcessRecord.make(400, path: "/opt/bin/helper", user: 0)
    let more = [ProcessRecord.make(300, path: "/opt/bin/other"), helper]
    let subject = CleanupSubject.processes([200, 300, 400].map(Self.key))
    let now = Self.orphaned.with {
      $0.processes += more
      $0.keepAwake = [300]
    }

    let again = try #require(
      try confirm(subject, shown: Self.tree.with { $0.processes += more }, now: now).askedAgain)

    #expect(Set(again.signalled) == [200, 202, 300])
    #expect(again.refused == [CleanupPlan.Refusal(process: helper.key, reason: .notYours)])
  }

  // MARK: What an application has left behind

  static let example = ProcessRecord.make(
    200, path: "/Applications/Example.app/Contents/MacOS/Example")
  static let ofExample = CleanupSubject.process(example.key, withWhatItStarted: true)

  /// It was to end with the one that has started it, and that has quit by itself.
  @Test func `an application that goes on is asked to quit as well`() throws {
    let other = "/Applications/Other.app/Contents/MacOS/Other"
    let before = Scene(processes: [Self.example, .make(210, parent: 200, path: other)])

    let confirmed = try #require(
      try confirm(Self.ofExample, shown: before, now: Scene(processes: [.make(210, path: other)]))
        .confirmed)

    #expect(confirmed.applications.map(\.pid) == [210])
    #expect(confirmed.targets.isEmpty)
  }

  /// A person was told that it ends with the application, and of no signal.
  @Test func `anything else that goes on gets a signal only when a person agrees to that`() throws {
    let worker = "/opt/bin/worker"
    let before = Scene(processes: [Self.example, .make(201, parent: 200, path: worker)])
    let now = Scene(processes: [.make(201, path: worker)])

    let again = try #require(try confirm(Self.ofExample, shown: before, now: now).askedAgain)

    #expect(again.signalled == [201])
    #expect(now.look.proposer.confirm(again, for: Self.ofExample).confirmed?.signalled == [201])
  }

  // MARK: What is not Stale any more

  /// A dev server that only its folder is known by can go for as long as nobody works there. While
  /// the dialog is open a Session in that folder goes to work.
  @Test(arguments: [false, true])
  func `what the app has called Stale and does not any more is asked about again`(
    isAboutFinding: Bool
  ) throws {
    let before = Scene.leftBehind(
      .make(200, path: Rules.node, arguments: Rules.dev, cwd: Scene.storefront))
    let now = before.with { scene in
      scene.processes += [Scene.terminal, Scene.shell, Scene.window]
      scene.sessions = [
        .make(
          "b", root: Scene.window, project: Scene.storefront, title: "Checkout redesign",
          state: .working, lastActivity: Scene.now)
      ]
    }
    let subject =
      isAboutFinding
      ? ConfirmedProposalTests.findings(of: before)
      : .process(Self.key(200), withWhatItStarted: true)

    let again = try #require(try confirm(subject, shown: before, now: now).askedAgain)

    #expect(again.sentences.contains { $0.contains("no longer counts as Stale.") })
    // Whoever has read that can say yes.
    #expect(now.look.proposer.confirm(again, for: subject).confirmed?.signalled == [200])
  }

  /// The newest of three copies has ended, so by now the Session uses the one before it.
  @Test func `what is no part of its finding any more is asked about by itself`() throws {
    let before = Scene.session(
      .idle, active: 2, Rules.mcpServer(200, after: 100), Rules.mcpServer(210, after: 2000),
      Rules.mcpServer(220, after: 9000))
    let now = before.with { $0.processes.removeAll { $0.pid == 220 } }
    let subject = ConfirmedProposalTests.findings(of: before)
    #expect(before.proposal(for: subject)?.signalled == [200, 210])

    let again = try #require(try confirm(subject, shown: before, now: now).askedAgain)

    #expect(again.keys.filter { $0.hasPrefix("notStale:") }.count == 1)
    #expect(now.look.proposer.confirm(again, for: subject).confirmed?.signalled == [200, 210])
  }

  /// The app has said of both that nobody needs them, and says it of one only by now.
  @Test func `one of a group that is not Stale any more is enough to be asked again`() throws {
    let pages = [200, 201].map { ProcessRecord.make($0, path: Rules.webContent.executablePath) }
    let scene = Scene(
      processes: pages,
      inducedLoad: [
        InducedLoad(
          id: "web-content:example", kind: .webContent(application: "example"),
          title: "Web content of Example",
          program: Program(name: "Example", part: "page", recordedName: "Example"),
          processes: pages.map(\.key))
      ])
    let findings = pages.map {
      StaleFinding(
        kind: .forgottenInducedLoad, reason: .projectQuiet(since: Scene.ago(hours: 3)),
        title: "Example", project: nil, session: nil, processes: [$0.key], memoryBytes: 0,
        canCleanUp: true)
    }
    let before = scene.look(finding: findings)
    let now = scene.look(finding: [findings[0]])
    let subject = CleanupSubject.group(try #require(before.groups.first).id)
    let shown = try #require(before.proposer.proposal(for: subject))
    #expect(shown.signalled == [200, 201])

    let again = try #require(now.proposer.confirm(shown, for: subject).askedAgain)

    #expect(again.keys.contains("notStale:Web content of Example"))
    #expect(now.proposer.confirm(again, for: subject).confirmed?.signalled == [200, 201])
  }

  /// One of its windows has closed meanwhile, and nobody has collected that yet.
  @Test func `what has ended is no reason to ask about the rest again`() throws {
    func scene(isOpen: Bool) -> Scene {
      let other = ProcessRecord.make(300, path: "/opt/bin/claude", zombie: !isOpen)
      return Scene.session(.idle, active: 30).with {
        $0.processes.append(other)
        $0.sessions = [
          .make(
            "a", root: Scene.window, project: Scene.storefront, title: "Checkout redesign",
            state: .idle, lastActivity: Scene.ago(hours: 30), otherWindows: [other])
        ]
      }
    }
    let subject = CleanupSubject.session(scene(isOpen: true).id("a"))
    #expect(scene(isOpen: true).findings.map(\.kind) == [.idleSession])
    #expect(scene(isOpen: true).proposal(for: subject)?.signalled == [300, 100])

    let answer = try confirm(subject, shown: scene(isOpen: true), now: scene(isOpen: false))

    #expect(answer.confirmed?.signalled == [100])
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

    #expect(try confirm(subject, shown: open, now: closed).confirmed?.signalled == [200])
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

    #expect(try confirm(subject, now: now).confirmed?.signalled == [200, 201, 202])
  }
}
