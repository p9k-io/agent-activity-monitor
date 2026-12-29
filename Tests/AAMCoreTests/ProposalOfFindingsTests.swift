import AAMCore
import Foundation
import Testing

/// What a person is asked when something Stale is to go. It may have stopped being Stale since they
/// saw it, and then the dialog has to say so instead of leaving it out.
struct ProposalOfFindingsTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let vite = ProposalOfProcessTests.vite
  static let esbuild = ProposalOfProcessTests.esbuild
  /// A dev server without anybody who needs it.
  static let idle = Scene.leftBehind(vite, esbuild)
  static let left = Scene.leftBehind(Rules.left)

  /// What a person saw before the Mac changed.
  static func seen(_ scene: Scene) -> [FindingReference] {
    scene.findings.map(FindingReference.init)
  }

  /// What is proposed now for what a person saw in another look.
  func proposal(_ scene: Scene, seenIn before: Scene? = nil) throws -> CleanupProposal {
    try #require(scene.proposal(for: .findings(Self.seen(before ?? scene))))
  }

  // MARK: Still Stale

  @Test func `what can go has nothing against it`() throws {
    let proposal = try proposal(Self.idle)

    #expect(proposal.title == "Clean up \"vite\"?")
    #expect(proposal.message == "Idle dev server in storefront: no work for 3h 2m.")
    #expect(proposal.asked == [Self.vite.key, Self.esbuild.key])
    #expect(proposal.signalled == [200, 201])
    #expect(proposal.cautions.isEmpty)
    #expect(proposal.canProceed)
  }

  @Test func `a finding is still the same one after its first process has ended`() throws {
    let scene = Scene.leftBehind(
      Rules.left,
      .make(210, path: Rules.node, arguments: ["node", "jobs/import.mjs"], markers: Rules.ofGone))
    let now = scene.with { $0.processes.removeFirst() }
    #expect(scene.findings.map(\.id) != now.findings.map(\.id))

    let proposal = try proposal(now, seenIn: scene)

    #expect(proposal.message == "Ownerless leftover in storefront: its Session ended 5h 2m ago.")
    #expect(proposal.signalled == [210])
    #expect(proposal.refused.isEmpty)
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `a finding that has come apart is still one thing to a person`() throws {
    // When the script ends, its two helpers are left, and each is a finding of its own.
    func helper(_ pid: Int32, _ path: String, parent: Int32) -> ProcessRecord {
      .make(pid, parent: parent, path: path, cwd: Scene.storefront, markers: Rules.ofGone)
    }
    let whole = Scene.leftBehind(
      Rules.left, helper(201, "/opt/bin/one", parent: 200), helper(202, "/opt/bin/two", parent: 200)
    )
    let apart = Scene.leftBehind(
      helper(201, "/opt/bin/one", parent: 1), helper(202, "/opt/bin/two", parent: 1))
    #expect(whole.findings.count == 1)
    #expect(apart.findings.count == 2)

    let proposal = try proposal(apart, seenIn: whole)

    #expect(proposal.title == "Clean up \"import.mjs\"?")
    #expect(proposal.signalled == [201, 202])
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `two findings that have become one are cleaned up once`() throws {
    let one = FindingReference(
      kind: .idleDevServer, title: "vite", processes: [Self.vite.key])
    let other = FindingReference(
      kind: .idleDevServer, title: "vite", processes: [Self.esbuild.key])

    let proposal = try #require(Self.idle.proposal(for: .findings([one, other])))

    #expect(proposal.title == "Clean up \"vite\"?")
    #expect(proposal.signalled == [200, 201])
  }

  @Test func `an Idle session among them ends as any Session does`() throws {
    let proposal = try proposal(.session(.idle, active: 30, Rules.importJob))

    #expect(proposal.title == "Clean up \"Checkout redesign\"?")
    #expect(proposal.message == "Idle session in storefront: no activity for 1d 6h.")
    #expect(proposal.signalled == [100, 200])
    // That the Session ends is what was asked for.
    #expect(proposal.cautions.isEmpty)
    #expect(proposal.resume.map(\.command) == ["claude --resume a"])
  }

  @Test func `a client that can go as well is no news`() throws {
    let scene = Scene.leftBehind(Rules.leftServer, Rules.leftBrowser, Scene.browser).with {
      $0.sockets = .connecting([(210, 200)])
    }
    let server = scene.findings.filter { $0.kind == .idleDevServer }.map(FindingReference.init)

    #expect(try #require(scene.proposal(for: .findings(server))).cautions.isEmpty)
    let used = scene.with { $0.sockets = .connecting([(210, 200), (70, 210)]) }
    #expect(
      try #require(used.proposal(for: .findings(server))).keys == ["client:Playwright browser"])
  }

  @Test func `a Session that goes on is only told to notice`() throws {
    // The server is Stale although its Session waits for an answer.
    let proposal = try proposal(.session(.waiting, active: 5, Rules.server))

    #expect(proposal.keys == ["mayContinue:claude-code:a"])
  }

  // MARK: Not Stale any more

  @Test func `what is no longer Stale says so, and when it worked`() throws {
    let now = Self.idle.with { $0.idle[201] = Rules.seen(minutes: 4) }
    #expect(now.findings.isEmpty)

    let proposal = try proposal(now, seenIn: Self.idle)

    #expect(proposal.title == "Clean up \"vite\"?")
    #expect(proposal.message == "Dev server in storefront. Idle for 4m.")
    #expect(proposal.signalled == [200, 201])
    #expect(
      proposal.cautions == [
        Caution(
          key: "notStale:vite", text: "\"vite\" no longer counts as Stale. It worked 4 min ago.")
      ])
    #expect(
      try self.proposal(now.with { $0.idle[201] = Rules.seen(minutes: 80) }, seenIn: Self.idle)
        .cautions.map(\.text) == ["\"vite\" no longer counts as Stale. It worked 1h 20m ago."])
  }

  @Test func `what works again says that instead of when it worked`() throws {
    let now = Self.idle.with { $0.idle[201] = Rules.busy(minutes: 1) }

    #expect(
      try proposal(now, seenIn: Self.idle).cautions == [
        Caution(key: "notStale:vite", text: "\"vite\" no longer counts as Stale."),
        Caution(key: "busy:vite", text: "esbuild is working right now."),
      ])
  }

  @Test func `nothing is told about work that nobody saw`() throws {
    let now = Self.idle.with { $0.idle[201] = .idle(since: Scene.ago(minutes: 30), exactly: false) }

    #expect(
      try proposal(now, seenIn: Self.idle).cautions.map(\.text) == [
        "\"vite\" no longer counts as Stale. It worked 3h 2m ago."
      ])
    let unwatched = now.with { $0.idle = [200: .notWatched, 201: .notWatched] }
    #expect(
      try proposal(unwatched, seenIn: Self.idle).cautions.map(\.text) == [
        "\"vite\" no longer counts as Stale."
      ])
  }

  @Test func `a server of a Session that went back to work tells why it is needed`() throws {
    let before = Scene.session(.idle, active: 5, Rules.server)
    let now = Scene.session(.working, Rules.server)
    #expect(before.findings.map(\.kind) == [.idleDevServer])

    let proposal = try proposal(now, seenIn: before)

    #expect(proposal.signalled == [200])
    #expect(
      proposal.cautions == [
        Caution(
          key: "notStale:dev.mjs",
          text: "\"dev.mjs\" no longer counts as Stale. It worked 3h 2m ago."),
        Caution(
          key: "working:claude-code:a",
          text: "The Session \"Checkout redesign\" is working right now."),
        Caution(
          key: "mayContinue:claude-code:a",
          text: "The Session \"Checkout redesign\" started it and may go on working when it ends."),
      ])
  }

  @Test func `a Session that is no longer idle is told by what it does`() throws {
    let before = Scene.session(.idle, active: 30, Rules.importJob)
    let working = Scene.session(.working, Rules.importJob).with {
      $0.idle[200] = Rules.busy(minutes: 1)
    }

    let proposal = try proposal(working, seenIn: before)

    #expect(proposal.title == "Clean up \"Checkout redesign\"?")
    #expect(proposal.message == "Claude Code in storefront.")
    #expect(proposal.signalled == [100, 200])
    #expect(
      proposal.cautions == [
        Caution(
          key: "notStale:claude-code:a", text: "\"Checkout redesign\" no longer counts as Stale."),
        Caution(
          key: "working:claude-code:a",
          text: "The Session \"Checkout redesign\" is working right now. Ending it stops that work "
            + "in the middle."),
      ])
    #expect(proposal.resume.map(\.command) == ["claude --resume a"])
    let used = Scene.session(.idle, active: 0.1, Rules.importJob).with {
      $0.idle[100] = Rules.seen(minutes: 6)
    }
    #expect(
      try self.proposal(used, seenIn: before).cautions.map(\.text) == [
        "\"Checkout redesign\" no longer counts as Stale. It worked 6 min ago."
      ])
  }

  @Test func `what is gone is left out, and without anything there is nothing to ask`() throws {
    let both = Scene.leftBehind(
      Rules.left, .make(210, path: "/opt/bin/other", markers: Rules.ofGone))
    let one = Scene.leftBehind(.make(210, path: "/opt/bin/other", markers: Rules.ofGone))

    let proposal = try proposal(one, seenIn: both)

    #expect(proposal.title == "Clean up \"other\"?")
    #expect(proposal.signalled == [210])
    #expect(proposal.refused.isEmpty)
    #expect(Scene.leftBehind().proposal(for: .findings(Self.seen(both))) == nil)
    #expect(Self.idle.proposal(for: .findings([])) == nil)
  }

  /// The system gives a number to somebody else once its process has ended.
  @Test func `whoever has got the number of a process a person saw is not among them`() throws {
    let other = ProcessRecord.make(
      201, path: "/opt/bin/other", cwd: Scene.storefront, startedAfter: 60)
    let now = Self.idle.with {
      $0.processes = [Self.vite, other]
      $0.idle = [200: Rules.seen(minutes: 4), 201: Rules.seen(minutes: 4)]
    }
    #expect(now.findings.isEmpty)

    let proposal = try proposal(now, seenIn: Self.idle)

    #expect(proposal.asked == [Self.vite.key])
    #expect(proposal.signalled == [200])
    let onlyOther = now.with { $0.processes = [other] }
    #expect(onlyOther.proposal(for: .findings(Self.seen(Self.idle))) == nil)
  }

  /// A person has agreed to something else then.
  @Test func `a finding of another kind is another finding`() throws {
    let seen = FindingReference(kind: .idleHelper, title: "node", processes: [Self.vite.key])

    let proposal = try #require(Self.idle.proposal(for: .findings([seen])))

    #expect(proposal.keys == ["notStale:node"])
  }

  @Test func `what has ended and waits to be collected is gone as well`() {
    let now = Scene.leftBehind(
      .make(200, path: "node", zombie: true, markers: Rules.ofGone))

    #expect(now.proposal(for: .findings(Self.seen(Self.left))) == nil)
  }

  // MARK: Several

  @Test func `findings of one name are told apart`() throws {
    let scene = Scene.leftBehind(
      Self.vite,
      .make(300, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"], cwd: "/work/mobile")
    ).with {
      $0.memory.sessions[SessionID(harness: .codex, value: "old")] = Memory.PastSession(
        project: Project(root: "/work/mobile"), title: nil, markers: [:],
        lastSeenAt: Scene.ago(hours: 5), endedAt: Scene.ago(hours: 5))
    }
    #expect(scene.findings.count == 2)
    let now = scene.with {
      $0.idle = [200: Rules.busy(minutes: 1), 300: Rules.seen(minutes: 8)]
    }

    let proposal = try proposal(now, seenIn: scene)

    #expect(proposal.title == "Clean up 2 findings?")
    #expect(proposal.message == "In 2 Projects.")
    #expect(
      Set(proposal.keys) == ["notStale:vite 200", "notStale:vite 300", "busy:vite 200"])
  }

  // MARK: What speaks against it

  @Test func `what would end although it is not Stale is named`() throws {
    let scene = Scene.session(
      .working, Rules.left, .make(201, parent: 200, path: "/opt/bin/worker", markers: ["ID": "a"]),
      .make(202, parent: 200, path: "/opt/bin/worker", markers: ["ID": "a"])
    ).with { $0.memory = Scene.leftBehind().memory }

    let proposal = try proposal(scene)

    #expect(proposal.signalled == [200, 201, 202])
    #expect(
      proposal.cautions == [
        Caution(
          key: "mayContinue:claude-code:a",
          text: "The Session \"Checkout redesign\" started it and may go on working when it ends."),
        Caution(key: "alsoEnds:worker", text: "worker runs in it and ends too."),
      ])
  }

  /// The words are those of the Verdict, whichever way a person has come to the dialog.
  @Test(arguments: [
    (Scene.item(pid: 100), "It comes back: a background item starts it again: com.example.sync."),
    (
      Scene.item(pid: 100, restart: .never, every: 600),
      "It comes back: a background item starts it again every 10 min: com.example.sync."
    ),
    (
      Scene.item(pid: 100, restart: .never),
      "It belongs to a background item, which may start it again: com.example.sync."
    ),
  ])
  func `a Session that launchd would start again says so`(launch: LaunchState, text: String) throws
  {
    let scene = Rules.unattended(launch, Rules.importJob)
    let comesBack = Caution(key: "comesBack", text: text)

    #expect(try proposal(scene).cautions == [comesBack])
    #expect(try #require(scene.proposal(for: .session(scene.id("a")))).cautions == [comesBack])
    #expect(try #require(scene.proposal(ending: 100)).cautions.last == comesBack)
    #expect(
      try proposal(scene.with { $0.kept = Rules.keeping(Rules.importJob) }).keys
        == ["kept:node", "comesBack"])
  }

  /// The worker carries the marker of the Session, and launchd runs it.
  @Test func `only what ends is said to come back`() throws {
    let scene = Scene.session(
      .idle, active: 30, .make(200, path: "/opt/bin/worker", markers: ["ID": "a"])
    ).with { $0.launch = Scene.item() }

    #expect(try proposal(scene).keys == ["comesBack"])
    #expect(try #require(scene.proposal(ending: 200)).keys.contains("comesBack"))
    #expect(try #require(scene.proposal(ending: 100)).signalled == [100])
    #expect(try !#require(scene.proposal(ending: 100)).keys.contains("comesBack"))
  }

  @Test func `what PM2 starts again says so, unless PM2 ends as well`() throws {
    let scene = Scene.leftBehind(Rules.leftPM2, Rules.managed(by: 60))
    let all = Self.seen(scene)
    let server = all.filter { $0.kind == .idleDevServer }

    #expect(
      try #require(scene.proposal(for: .findings(server))).cautions == [
        Caution(key: "comesBack", text: "It comes back: PM2 starts it again.")
      ])
    for findings in [all, all.filter { $0.kind == .ownerlessLeftover }] {
      let proposal = try #require(scene.proposal(for: .findings(findings)))
      #expect(proposal.signalled == [60, 200])
      #expect(proposal.cautions.isEmpty)
    }
  }

  @Test func `an application in it is asked to quit, which says enough`() throws {
    let scene = Scene.leftBehind(
      Rules.left, .make(201, parent: 200, path: ProposalOfProcessTests.app),
      .make(202, parent: 201, path: "/opt/bin/worker"))

    let proposal = try proposal(scene)

    #expect(proposal.applications.map(\.pid) == [201])
    #expect(proposal.keys == ["application:Example"])
  }

  @Test func `the app itself stays, and what else is in the finding goes`() throws {
    let proposal = try proposal(Rules.withApp)

    #expect(proposal.signalled == [202])
    #expect(proposal.refused == [CleanupPlan.Refusal(process: Rules.left.key, reason: .protected)])
    #expect(
      proposal.cautions == [
        Caution(
          key: "app", text: "Agent Activity Monitor runs in it, so that part is left alone.")
      ])
  }

  @Test func `so does what must not be ended whoever has started it`() throws {
    let scene = Scene.leftBehind(
      Rules.left, .make(201, parent: 200, path: Rules.loginwindow, markers: Rules.ofGone))

    let proposal = try proposal(scene)

    #expect(proposal.signalled == [200])
    #expect(proposal.refused.map(\.process) == [scene.processes[1].key])
    #expect(
      proposal.cautions == [
        Caution(
          key: "stays:loginwindow",
          text: "loginwindow runs in it and has to stay, so that part is left alone.")
      ])
  }

  /// Whoever points at one process of a finding is told of what runs in that one, and of nothing
  /// that runs beside it.
  @Test func `what must not be ended is told of to whoever takes along what it runs in`() throws {
    let scene = Scene.leftBehind(
      Rules.left, .make(201, parent: 200, path: Rules.loginwindow, markers: Rules.ofGone),
      .make(
        210, path: Rules.node, arguments: ["node", "jobs/import.mjs"], cwd: Scene.storefront,
        markers: Rules.ofGone))

    #expect(scene.findings.map { $0.processes.map(\.pid) } == [[200, 201, 210]])
    #expect(try #require(scene.proposal(ending: 200)).keys == ["stays:loginwindow"])
    #expect(try #require(scene.proposal(ending: 210)).keys.isEmpty)
  }

  @Test func `an Idle session stays as a whole when the app runs in its window`() throws {
    let scene = ProposalOfSessionTests.withApp(
      below: 100, .session(.idle, active: 30, Rules.importJob))

    let proposal = try proposal(scene)

    #expect(proposal.title == "Clean up \"Checkout redesign\"?")
    #expect(proposal.ending.isEmpty)
    #expect(!proposal.canProceed)
    #expect(proposal.refused.map(\.process) == [Scene.window.key])
    #expect(proposal.keys == ["app"])
  }

  @Test func `what nobody can tell is told last`() throws {
    func text(_ change: (inout Scene) -> Void) throws -> [String] {
      try proposal(Self.left.with(change)).cautions.map { "\($0.key): \($0.text)" }
    }

    #expect(
      try text { $0.idle[200] = .notWatched }
        == ["unwatched:import.mjs: Nobody has watched whether \"import.mjs\" still works."])
    #expect(
      try text { $0.idle[200] = .idle(since: Scene.ago(minutes: 3), exactly: false) }
        == ["unwatched:import.mjs: The app has seen \"import.mjs\" idle for only 3 min."])
    #expect(
      try text { $0.idle[200] = .idle(since: Scene.ago(minutes: 0.5), exactly: false) }
        == ["unwatched:import.mjs: The app has seen \"import.mjs\" idle for less than a minute."])
    #expect(
      try text {
        $0.keepAwake = nil
        $0.sockets = nil
      } == [
        "clientsUnknown: macOS does not say who is connected to it.",
        "awakeUnknown: macOS does not say whether it keeps this Mac awake.",
      ])
  }

  @Test func `an older copy of a server is named wherever a person ends it`() throws {
    let older = Rules.mcpServer(200, after: 100)
    let newer = Rules.mcpServer(210, after: 9000)
    let scene = Scene.session(.idle, active: 2, older, newer)
    let duplicate = "duplicate:210"

    #expect(try proposal(scene).keys == [duplicate, "mayContinue:claude-code:a"])
    #expect(
      try #require(scene.proposal(ending: 200)).keys == [duplicate, "mayContinue:claude-code:a"])
    // When both copies end, nobody misses the older one.
    #expect(try #require(scene.proposal(for: .session(scene.id("a")))).cautions.isEmpty)
    #expect(
      try #require(scene.proposal(for: .processes([older.key, newer.key]))).keys
        == ["mayContinue:claude-code:a"])
    #expect(try #require(scene.proposal(ending: 210)).keys == ["mayContinue:claude-code:a"])
  }

  @Test func `an engine does not end with a finding`() throws {
    let scene = ProposalOfEngineTests.service(.working, more: Rules.leftBrowser).with {
      $0.memory = Scene.leftBehind().memory
    }
    let reference = FindingReference(
      kind: .ownerlessLeftover, title: "Playwright browser",
      processes: [Rules.opencode.key, Rules.leftBrowser.key])

    let proposal = try #require(scene.proposal(for: .findings([reference])))

    #expect(proposal.signalled == [210])
    #expect(proposal.keys.isEmpty)
    let only = FindingReference(
      kind: .ownerlessLeftover, title: "opencode", processes: [Rules.opencode.key])
    #expect(scene.proposal(for: .findings([only]))?.canProceed != true)
  }
}
