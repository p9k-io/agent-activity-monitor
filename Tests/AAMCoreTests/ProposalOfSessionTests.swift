import AAMCore
import Foundation
import Testing

/// What a person is asked when a Session is to end.
struct ProposalOfSessionTests {
  typealias Scene = VerdictScene

  /// A Session with a server in its tree and one it has detached.
  static let detached = ProcessRecord.make(
    300, path: "/opt/bin/worker", rss: 40, markers: ["ID": "a"])
  static func session(_ state: SessionState = .idle, _ more: ProcessRecord...) -> Scene {
    Scene.session(state, active: 2, VerdictRulesTests.server, detached).with {
      $0.processes += more
    }
  }

  /// A window of OpenCode that is connected to the shared service, which runs a shell with a dev
  /// server and one more command for it. A worker has detached itself from the service.
  static func connected(
    _ state: SessionState = .idle, ownServer: Bool = false, running branches: Bool = true
  ) -> Scene {
    let engine = VerdictRulesTests.opencode
    let window = ProcessRecord.make(
      100, parent: 90, path: "/opt/bin/opencode", cwd: Scene.storefront, rss: 7, terminal: true)
    let language = ProcessRecord.make(101, parent: 100, path: "/opt/bin/gopls", rss: 3)
    let own = ProcessRecord.make(
      102, parent: 100, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--stdio"])
    let shell = ProcessRecord.make(220, parent: 200, path: "/bin/zsh", rss: 1000)
    let vite = ProcessRecord.make(
      221, parent: 220, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"],
      cwd: Scene.storefront, rss: 1000, markers: ["ID": "a"])
    let vitest = ProcessRecord.make(
      222, parent: 220, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vitest"],
      cwd: Scene.storefront, rss: 1000)
    let worker = ProcessRecord.make(300, path: "/opt/bin/worker", rss: 1000, markers: ["ID": "a"])
    return Scene(
      processes: [Scene.terminal, Scene.shell, window, language, engine]
        + (ownServer ? [own] : []) + (branches ? [shell, vite, vitest, worker] : []),
      sessions: [
        .make(
          "a", root: window, harness: .openCode, project: Scene.storefront,
          title: "Checkout redesign", state: state, lastActivity: Scene.ago(hours: 2),
          resume: "opencode --session a", markers: ["ID": ["a"]],
          branches: branches ? [shell] : [], engines: branches || !ownServer ? [engine] : [])
      ],
      engines: [Engine(root: engine.key, harness: .openCode, comesBack: true)])
  }

  func proposal(_ scene: Scene, of session: String = "a") throws -> CleanupProposal {
    try #require(scene.proposal(for: .session(scene.id(session))))
  }

  @Test func `a Session ends with everything attributed to it`() throws {
    let proposal = try proposal(Self.session())

    #expect(proposal.title == "End the Session \"Checkout redesign\"?")
    #expect(proposal.message == "Claude Code in storefront. Last active 2h 0m ago.")
    // Each before what it has started. The worker hangs below nothing.
    #expect(proposal.signalled == [300, 100, 200])
    #expect(proposal.staysRunning.isEmpty)
    #expect(proposal.takenAt == Scene.now)
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `what ends goes by the names a person knows, and not by those of its files`() throws {
    // The file of the dev server is `node`.
    #expect(
      try proposal(Self.session()).ending.map(\.name) == ["worker", "Claude Code", "dev.mjs"])
    #expect(
      try proposal(Self.connected(ownServer: true)).ending.map(\.name)
        == ["OpenCode", "gopls", "OpenCode · server"])
  }

  @Test func `a window goes by its Harness when nobody knows the name of its file`() throws {
    let scene = Self.session().with {
      $0.processes[2] = .make(100, parent: 90, path: "/opt/example/.wrapped", terminal: true)
    }

    #expect(try proposal(scene).ending.map(\.name) == ["worker", "Claude Code", "dev.mjs"])
  }

  // MARK: Windows on a shared service

  @Test func `of a Session in the shared service only the window ends`() throws {
    let proposal = try proposal(Self.connected())

    #expect(proposal.signalled == [100, 101])
    #expect(proposal.memoryBytes == 10)
    #expect(proposal.staysRunning.map(\.pid) == [220, 221, 222, 300])
    #expect(
      proposal.cautions == [
        Caution(
          key: "onlyWindow:opencode:a",
          text: "Only the window closes. The conversation stays in the shared OpenCode service. "
            + "Still running there: vite, vitest and 2 more.")
      ])
    #expect(proposal.resume.map(\.command) == ["opencode --session a"])
  }

  @Test func `a working Session goes on in the shared service, and the dialog says so`() throws {
    let proposal = try proposal(Self.connected(.working, running: false))

    #expect(proposal.staysRunning.isEmpty)
    #expect(
      proposal.cautions == [
        Caution(key: "onlyWindow:opencode:a", text: "Only the window closes."),
        Caution(
          key: "working:opencode:a",
          text: "The Session goes on working in the shared OpenCode service."),
      ])
    #expect(
      try self.proposal(Self.connected(.working)).text("onlyWindow:opencode:a")
        == "Only the window closes. Still running in the shared OpenCode service: vite, vitest "
        + "and 2 more.")
  }

  /// One of its agents works, although the conversation itself has answered.
  @Test func `work in the background goes on in the shared service, and the dialog says so`() throws
  {
    #expect(
      try proposal(Self.connected(.background, running: false)).cautions == [
        Caution(
          key: "onlyWindow:opencode:a",
          text: "Only the window closes. The conversation stays in the shared OpenCode service."),
        Caution(
          key: "background:opencode:a",
          text: "Work the Session \"Checkout redesign\" started goes on in the background, in the "
            + "shared OpenCode service."),
      ])
    // What runs in a server of its own ends with that.
    #expect(
      try proposal(Self.connected(.background, ownServer: true)).text("background:opencode:a")
        == "Work the Session \"Checkout redesign\" started is still running in the background.")
  }

  @Test func `of many windows on the shared service the dialog says all that in short`() throws {
    let scene = Self.connected(.background, running: false).with { scene in
      for number in 1...3 {
        let window = ProcessRecord.make(
          110 + Int32(number), parent: 90, path: "/opt/bin/opencode", terminal: true)
        scene.processes.append(window)
        scene.sessions.append(
          .make(
            "b\(number)", root: window, harness: .openCode, title: "Task \(number)",
            state: .background, engines: [VerdictRulesTests.opencode]))
      }
    }

    let proposal = try #require(scene.proposal(ending: 80))

    #expect(proposal.keys.filter { $0.hasPrefix("background:") }.count == 4)
    #expect(
      proposal.sentences == [
        "Only the windows of 4 Sessions close: \"Checkout redesign\", \"Task 1\", \"Task 2\" and 1 "
          + "more. The conversations stay in the shared OpenCode service.",
        "Work 4 of these Sessions started goes on in the background, in the shared OpenCode "
          + "service: \"Checkout redesign\", \"Task 1\", \"Task 2\" and 1 more.",
      ])
  }

  @Test func `a window with a server of its own ends with that, and its branches go on`() throws {
    let proposal = try proposal(Self.connected(ownServer: true))

    #expect(proposal.signalled == [100, 101, 102])
    #expect(proposal.staysRunning.map(\.pid) == [220, 221, 222, 300])
    #expect(
      proposal.cautions == [
        Caution(
          key: "onlyWindow:opencode:a",
          text: "Still running in the shared OpenCode service: vite, vitest and 2 more.")
      ])
  }

  @Test func `a window with a server of its own and nothing in the service just ends`() throws {
    let proposal = try proposal(Self.connected(ownServer: true, running: false))

    #expect(proposal.signalled == [100, 101, 102])
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `an Idle session in the shared service counts only what ends with it`() throws {
    let scene = Self.connected().with {
      $0.sessions = [
        .make(
          "a", root: $0.processes[2], harness: .openCode, project: Scene.storefront,
          title: "Checkout redesign", lastActivity: Scene.ago(hours: 30),
          branches: [$0.processes[5]], engines: [VerdictRulesTests.opencode])
      ]
    }

    let finding = try #require(scene.findings.first { $0.kind == .idleSession })

    #expect(finding.processes.map(\.pid) == [100, 101])
    #expect(finding.memoryBytes == 10)
  }

  // MARK: Several windows

  @Test func `every window of a Session ends with it`() throws {
    let proposal = try proposal(
      VerdictRulesTests.secondWindow(.make(300, parent: 90, path: "/opt/bin/claude")))

    #expect(proposal.signalled == [100, 300])
  }

  @Test func `a window that has ended and was not collected yet counts no more`() throws {
    let scene = VerdictRulesTests.secondWindow(
      .make(300, parent: 90, path: "/opt/bin/claude", zombie: true))

    #expect(try proposal(scene).signalled == [100])
    #expect(
      try #require(scene.proposal(ending: 100)).text("inside:claude-code:a")
        == "This ends the whole Session \"Checkout redesign\".")
  }

  // MARK: A window that has to stay

  /// Somebody has started the app in a window of the Session, or in what that has started.
  static func withApp(below parent: Int32, _ scene: Scene) -> Scene {
    scene.with {
      $0.processes.append(.make(500, parent: parent, path: VerdictRulesTests.app))
      $0.protected = [500, parent, 90, 80]
    }
  }

  @Test func `a Session whose window has to stay is left alone, with all it has started`() throws {
    let proposal = try proposal(Self.withApp(below: 100, Self.session()))

    #expect(proposal.title == "End the Session \"Checkout redesign\"?")
    #expect(proposal.message == "Agent Activity Monitor runs in it.")
    #expect(proposal.ending.isEmpty)
    #expect(!proposal.canProceed)
    #expect(
      proposal.refused == [CleanupPlan.Refusal(process: Scene.window.key, reason: .protected)])
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `one window that has to stay is enough for that`() throws {
    let second = ProcessRecord.make(300, parent: 90, path: "/opt/bin/claude")
    let scene = Self.withApp(below: 300, VerdictRulesTests.secondWindow(second))

    let proposal = try proposal(scene)

    #expect(!proposal.canProceed)
    #expect(proposal.refused.map(\.process) == [second.key])
    // The other window can be closed, and the Session goes on in this one.
    #expect(
      try #require(scene.proposal(ending: 100)).text("inside:claude-code:a")
        == "A window of the Session \"Checkout redesign\" closes. It goes on in another one.")
  }

  // MARK: What else is in it

  @Test func `another Session in it is named, with what it does and how to reopen it`() throws {
    let nested = ProcessRecord.make(400, parent: 100, path: "/opt/bin/codex")
    let own = ProcessRecord.make(410, path: "/opt/bin/worker", markers: ["ID": "b"])
    let scene = Self.session(.idle, nested, own).with {
      $0.sessions.append(
        .make(
          "b", root: nested, harness: .codex, title: "Rate limiter", state: .working,
          resume: "codex resume b", markers: ["ID": ["b"]]))
    }

    let proposal = try proposal(scene)

    #expect(proposal.signalled.contains(400))
    #expect(
      proposal.cautions == [
        Caution(
          key: "inside:codex:b",
          text: "The Session \"Rate limiter\" runs in it and ends with it."),
        Caution(
          key: "working:codex:b",
          text: "The Session \"Rate limiter\" is working right now. Ending it stops that work in "
            + "the middle."),
      ])
    #expect(proposal.resume.map(\.command) == ["claude --resume a", "codex resume b"])
    // Nobody asked for what the other Session has detached.
    #expect(proposal.staysRunning.map(\.pid) == [410])
  }

  // MARK: Which conversation it shows

  static func window(
    _ title: String?, knows conversation: Bool = true, other state: SessionState? = nil
  ) -> Scene {
    VerdictRulesTests.mayShow(title, active: 2).with {
      let other = SessionID(harness: .openCode, value: "b")
      $0.sessions = [
        .make(
          conversation ? "a" : "pid-100", root: Scene.window, harness: .openCode,
          project: Scene.storefront, title: conversation ? "Checkout redesign" : nil,
          state: conversation ? .idle : .unknown, lastActivity: Scene.ago(hours: 2),
          resume: conversation ? "opencode --session a" : nil,
          mayShow: OtherConversation(id: other, title: title, resumeCommand: "opencode --session b")
        )
      ]
      if let state {
        let engine = VerdictRulesTests.opencode
        $0.processes.append(engine)
        $0.engines = [Engine(root: engine.key, harness: .openCode, comesBack: true)]
        $0.sessions.append(
          .make(
            "b", root: engine, harness: .openCode, title: title, state: state, ownsRoot: false,
            engines: [engine]))
      }
    }
  }

  @Test func `a window that may show another conversation offers to reopen both`() throws {
    let proposal = try proposal(Self.window("Fix the login"))

    #expect(
      proposal.cautions == [
        Caution(
          key: "mayShow:opencode:a", text: "The window may show \"Fix the login\" by now.")
      ])
    #expect(
      proposal.resume.map(\.command) == ["opencode --session a", "opencode --session b"])
    #expect(proposal.resume.map(\.title) == ["Checkout redesign", "Fix the login"])
  }

  @Test func `the dialog says when that other conversation is working`() throws {
    #expect(
      try proposal(Self.window("Fix the login", other: .working)).text("mayShow:opencode:a")
        == "The window may show \"Fix the login\" by now. That Session is working right now.")
    #expect(
      try proposal(Self.window("Fix the login", other: .idle)).text("mayShow:opencode:a")
        == "The window may show \"Fix the login\" by now.")
  }

  @Test func `a window nobody can place offers the conversation it may show`() throws {
    let scene = Self.window("Fix the login", knows: false)

    let proposal = try proposal(scene, of: "pid-100")

    #expect(proposal.title == "End the Session \"OpenCode window\"?")
    #expect(
      proposal.text("mayShow:opencode:pid-100")
        == "Which conversation it shows cannot be told. It may be \"Fix the login\".")
    #expect(proposal.resume.map(\.command) == ["opencode --session b"])
  }

  @Test func `a conversation without a title is called another one`() throws {
    #expect(
      try proposal(Self.window(nil)).text("mayShow:opencode:a")
        == "The window may show another conversation by now.")
    #expect(
      try proposal(Self.window(nil, knows: false), of: "pid-100")
        .text("mayShow:opencode:pid-100") == "Which conversation it shows cannot be told.")
  }

  // MARK: Nothing to propose

  @Test func `a Session without a window cannot be ended, and the reason is told`() {
    func windowless(isOpenInApp: Bool?, mayBeOpenInEditor: Bool = false) -> Session {
      let engine = VerdictRulesTests.opencode
      return Session(
        id: SessionID(harness: .openCode, value: "w"), root: engine.key,
        project: Project(root: Scene.storefront), workingDirectory: Scene.storefront,
        title: "Import job", state: .working, lastActivityAt: nil, resumeCommand: nil,
        markers: [:], ownsRoot: false, engines: [engine.key], isOpenInApp: isOpenInApp,
        mayBeOpenInEditor: mayBeOpenInEditor)
    }
    let scene = VerdictRulesTests.engine(runs: 1)

    #expect(scene.proposal(for: .session(scene.id("ses0"))) == nil)
    #expect(
      windowless(isOpenInApp: false).cannotEndReason
        == "It has no window to close. Its processes can be ended one by one.")
    #expect(
      windowless(isOpenInApp: true).cannotEndReason
        == "It is open in the OpenCode app, together with other conversations. Its processes can "
        + "be ended one by one.")
    #expect(
      windowless(isOpenInApp: nil).cannotEndReason
        == "It has no window of its own, and may be open in the OpenCode app. Its processes can "
        + "be ended one by one.")
    #expect(
      windowless(isOpenInApp: false, mayBeOpenInEditor: true).cannotEndReason
        == "It has no window of its own, and may be open in an editor. Its processes can be ended "
        + "one by one.")
    #expect(
      windowless(isOpenInApp: nil, mayBeOpenInEditor: true).cannotEndReason
        == "It has no window of its own, and may be open in the OpenCode app or in an editor. Its "
        + "processes can be ended one by one.")
    // What is known comes before what may be.
    #expect(
      windowless(isOpenInApp: true, mayBeOpenInEditor: true).cannotEndReason
        == windowless(isOpenInApp: true).cannotEndReason)
    #expect(Self.session().sessions[0].cannotEndReason == nil)
  }

  @Test func `there is nothing to propose for a Session that is gone`() {
    let gone = SessionID(harness: .claudeCode, value: "gone")

    #expect(Self.session().proposal(for: .session(gone)) == nil)
  }
}
