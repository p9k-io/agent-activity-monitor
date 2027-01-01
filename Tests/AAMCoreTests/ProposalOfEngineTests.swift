import AAMCore
import Foundation
import Testing

/// What a person is asked when the service that works for many windows is to end. The windows stay
/// open, so the dialog has to say whose work it cuts off.
struct ProposalOfEngineTests {
  typealias Scene = VerdictScene

  static let comesBack =
    "OpenCode starts it again as soon as a window needs it. "
    + "The conversations go on then, the tools do not."
  static let tool = ProcessRecord.make(201, parent: 200, path: "/opt/bin/worker", rss: 5)

  /// The shared service with Sessions in these states, called Conversation 0, 1 and so on.
  static func service(_ states: SessionState..., more: ProcessRecord...) -> Scene {
    let root = VerdictRulesTests.opencode
    return Scene(
      processes: [root] + more,
      sessions: states.indices.map {
        .make(
          "ses\($0)", root: root, harness: .openCode, title: "Conversation \($0)",
          state: states[$0], lastActivity: Scene.now, ownsRoot: false, engines: [root])
      },
      engines: [Engine(root: root.key, harness: .openCode, comesBack: true)])
  }

  func proposal(_ scene: Scene, ending pid: Int32 = 200, alone: Bool = false) throws
    -> CleanupProposal
  {
    try #require(scene.proposal(ending: pid, alone: alone))
  }

  @Test func `the shared service ends with its tools, and whose work that cuts off is told`() throws
  {
    let scene = Self.service(
      .idle, .working, .waiting, .background, .working, .working, more: Self.tool)

    let proposal = try proposal(scene)

    #expect(proposal.title == "End the shared OpenCode service?")
    #expect(proposal.message == Self.comesBack)
    #expect(proposal.signalled == [200, 201])
    #expect(
      proposal.cautions == [
        Caution(
          key: "serves:opencode",
          text:
            "6 Sessions run in it, 4 of them are working: \"Conversation 1\", \"Conversation 4\" "
            + "and 2 more. Their work is cut off and the tools they started there end.")
      ])
    #expect(proposal.staysRunning.isEmpty)
    #expect(proposal.resume.isEmpty)
  }

  @Test func `the sentence fits however many Sessions there are and whatever they do`() throws {
    func text(_ states: SessionState...) throws -> String? {
      let scene = Self.service().with {
        $0.sessions = states.indices.map {
          .make(
            "ses\($0)", root: VerdictRulesTests.opencode, harness: .openCode,
            title: "Conversation \($0)", state: states[$0], lastActivity: Scene.now,
            ownsRoot: false, engines: [VerdictRulesTests.opencode])
        }
      }
      return try proposal(scene).text("serves:opencode")
    }

    #expect(
      try text(.working)
        == "The Session \"Conversation 0\" runs in it and is working. Its work is cut off and the "
        + "tools it started there end.")
    #expect(
      try text(.waiting)
        == "The Session \"Conversation 0\" runs in it. The tools it started there end.")
    #expect(
      try text(.waiting, .waiting)
        == "2 Sessions run in it: \"Conversation 0\" and \"Conversation 1\". The tools they started "
        + "there end.")
    #expect(
      try text(.waiting, .background)
        == "2 Sessions run in it, 1 of them is working: \"Conversation 1\". Its work is cut off and "
        + "the tools they started there end.")
    #expect(
      try text(.working, .working)
        == "2 Sessions run in it, all of them are working: \"Conversation 0\" and "
        + "\"Conversation 1\". Their work is cut off and the tools they started there end.")
  }

  @Test func `without a Session there is nothing to be careful about`() throws {
    let proposal = try proposal(Self.service())

    #expect(
      proposal.message
        == "No Session runs in it right now. OpenCode starts it again as soon as a window needs it."
    )
    #expect(proposal.cautions.isEmpty)
  }

  @Test func `a server a person has started says nothing about coming back`() throws {
    let scene = Self.service(.idle).with {
      $0.engines = [
        Engine(root: VerdictRulesTests.opencode.key, harness: .openCode, comesBack: false)
      ]
    }

    let proposal = try proposal(scene)

    #expect(proposal.title == "End the OpenCode server?")
    #expect(proposal.message == "Idle for 3h 2m.")
    #expect(proposal.keys == ["serves:opencode"])
    #expect(
      try self.proposal(scene.with { $0.sessions = [] }).message
        == "No Session runs in it right now. Idle for 3h 2m.")
  }

  @Test func `a window somewhere else that leaves its work to the service counts`() throws {
    let proposal = try proposal(VerdictRulesTests.engineOfWindow)

    #expect(proposal.signalled == [200])
    #expect(
      proposal.cautions == [
        Caution(
          key: "serves:opencode",
          text: "The Session \"Checkout redesign\" runs in it. The tools it started there end.")
      ])
    // Its window stays open.
    #expect(proposal.staysRunning.isEmpty)
    #expect(proposal.resume.isEmpty)
  }

  @Test func `a Session whose window is in the service ends with it`() throws {
    let scene = VerdictRulesTests.engineWithGuest.with {
      $0.sessions[0] = .make(
        "a", root: VerdictRulesTests.guest, project: Scene.storefront, title: "Checkout redesign",
        state: .working, lastActivity: Scene.now, resume: "claude --resume a")
    }

    let proposal = try proposal(scene)

    #expect(proposal.keys == ["serves:opencode", "inside:claude-code:a"])
    #expect(proposal.resume.map(\.command) == ["claude --resume a"])
  }

  @Test func `a Session that has only one of its windows in the service is told as well`() throws {
    let second = ProcessRecord.make(300, path: "/opt/bin/claude")
    let scene = VerdictRulesTests.engineWithGuest.with {
      $0.processes.append(second)
      $0.sessions[0] = .make(
        "a", root: VerdictRulesTests.guest, title: "Checkout redesign", state: .working,
        otherWindows: [second])
    }

    let proposal = try proposal(scene)

    #expect(proposal.keys == ["serves:opencode", "inside:claude-code:a"])
    #expect(
      proposal.text("inside:claude-code:a")
        == "A window of the Session \"Checkout redesign\" closes. It goes on in another one.")
  }

  @Test func `whoever agrees to end the service agrees whatever its Sessions do by then`() throws {
    let shown = try proposal(Self.service(.idle, .idle))
    let now = try proposal(Self.service(.working, .waiting, .working, more: Self.tool))

    #expect(Set(now.keys).isSubset(of: shown.keys))
  }

  @Test func `what works in the service and who is connected to it is no news`() throws {
    let scene = Self.service(.working, more: Self.tool, Scene.browser).with {
      $0.idle = [
        200: VerdictRulesTests.busy(minutes: 1), 201: VerdictRulesTests.busy(minutes: 1),
      ]
      $0.sockets = .connecting([(70, 200)], unreadable: [201])
    }

    #expect(try proposal(scene).keys == ["serves:opencode"])
  }

  @Test func `what a person keeps, and what ends in another way, is told all the same`() throws {
    let example = ProcessRecord.make(210, parent: 200, path: ProposalOfProcessTests.app)
    let scene = Self.service(more: Self.tool, example).with {
      $0.kept = VerdictRulesTests.keeping(Self.tool)
      $0.processes[1] = .make(201, parent: 200, path: "/opt/bin/worker", ignoresPoliteRequest: true)
    }

    let proposal = try proposal(scene)

    #expect(proposal.applications == [example.key])
    #expect(proposal.keys == ["kept:worker", "application:Example", "stubborn"])
  }

  @Test func `of the service alone, its tools are left`() throws {
    let proposal = try proposal(Self.service(.working, more: Self.tool), alone: true)

    #expect(proposal.title == "End only the shared OpenCode service?")
    #expect(proposal.signalled == [200])
    #expect(
      proposal.message
        == Self.comesBack
        + " What it started is not ended: 1 process. It may still exit on its own "
        + "when it depends on this one.")
    #expect(
      proposal.text("serves:opencode")
        == "The Session \"Conversation 0\" runs in it and is working. Its work is cut off.")
  }

  // MARK: Engines that end because of something else

  /// Whoever has started an engine, each from the one a person points at to the one next to it.
  static let starters: [[ProcessRecord]] = [
    [VerdictRulesTests.pm2], [VerdictRulesTests.supervisord], [VerdictRulesTests.forever],
    [.make(200, path: "/opt/bin/node", arguments: ["npm start"])],
    [
      VerdictRulesTests.pm2,
      .make(61, parent: 60, path: "/opt/bin/node", arguments: ["npm start"]),
      .make(62, parent: 61, path: "/bin/sh", arguments: ["sh", "-c", "opencode serve; date"]),
    ],
    [Scene.terminal, Scene.shell],
    // npm hands on that it was asked to exit, and turbo ends with what it runs.
    [
      .make(200, path: "/opt/bin/node", arguments: ["npm start"]),
      .make(201, parent: 200, path: "/opt/bin/turbo", arguments: ["turbo", "run", "serve"]),
    ],
    [
      .make(200, path: "/opt/bin/node", arguments: ["npm start"]),
      .make(201, parent: 200, path: "/bin/sh", arguments: ["sh", "-c", "turbo run serve; date"]),
      .make(202, parent: 201, path: "/opt/bin/turbo", arguments: ["turbo", "run", "serve"]),
    ],
    // An application with a server of its own.
    [.make(80, path: "/Applications/OpenCode.app/Contents/MacOS/OpenCode")],
  ]

  @Test(arguments: starters, [false, true])
  func `whoever ends what has started an engine is told whose work that may cut off`(
    starters: [ProcessRecord], alone: Bool
  ) throws {
    let scene = Scene(processes: starters).serving(below: starters.last!.pid)

    let proposal = try proposal(scene, ending: starters[0].pid, alone: alone)

    #expect(!proposal.ending.map(\.process.pid).contains(300))
    #expect(
      proposal.cautions.filter { $0.key != "programs" } == [
        Caution(
          key: "mayEnd:opencode",
          text: "The OpenCode server runs in it and may end too. "
            + "2 Sessions run in that, 1 of them is working: \"Conversation 0\".")
      ])
  }

  @Test func `that is told also when few Sessions run in there or none`() throws {
    func text(_ count: Int) throws -> String? {
      try proposal(Scene(processes: [VerdictRulesTests.pm2]).serving(count, below: 60), ending: 60)
        .text("mayEnd:opencode")
    }

    #expect(try text(0) == "The OpenCode server runs in it and may end too.")
    #expect(
      try text(1)
        == "The OpenCode server runs in it and may end too. "
        + "The Session \"Conversation 0\" runs in that and is working.")
  }

  @Test func `an engine that has started another one may take it along`() throws {
    let scene = Self.service(.working, more: Self.tool).serving(0, below: 201)

    #expect(try proposal(scene).keys == ["serves:opencode", "mayEnd:opencode"])
  }

  /// An update leaves the shells of the old service to the new one, and one of them may have started
  /// that.
  @Test func `a service that one of its own shells has started does not end because of itself`()
    throws
  {
    let scene = Scene(processes: [.make(201, path: "/bin/zsh")])
      .serving(below: 201, isShared: true).with { $0.parents = [201: 300] }

    let proposal = try proposal(scene, ending: 300)

    #expect(proposal.signalled == [300, 201])
    #expect(proposal.keys == ["serves:opencode"])
  }

  /// What the script has started goes on and with it the engine, however that came to be.
  @Test func `an engine goes on when whoever has started it does`() throws {
    let script = ProcessRecord.make(60, path: "/opt/bin/node", arguments: ["node", "all.mjs"])
    let worker = ProcessRecord.make(61, parent: 60, path: "/opt/bin/worker")
    let scene = Scene(processes: [script, worker]).serving(below: 61)

    #expect(try proposal(scene, ending: 60).keys == ["mayEnd:opencode"])
    #expect(try proposal(scene, ending: 60, alone: true).keys == [])
  }

  /// npm asks the script to exit, and that leaves its worker alone as it does when it ends by itself.
  @Test func `and so it does when npm runs that script`() throws {
    let runner = ProcessRecord.make(59, path: "/opt/bin/node", arguments: ["npm start"])
    let script = ProcessRecord.make(
      60, parent: 59, path: "/opt/bin/node", arguments: ["node", "all.mjs"])
    let worker = ProcessRecord.make(61, parent: 60, path: "/opt/bin/worker")
    let scene = Scene(processes: [runner, script, worker]).serving(below: 61)

    #expect(try proposal(scene, ending: 59).keys == ["mayEnd:opencode"])
    #expect(try proposal(scene, ending: 59, alone: true).keys == [])
  }

  @Test func `a window has started the shared service for everybody`() throws {
    let window = VerdictRulesTests.restingWindow

    #expect(
      try proposal(window.serving(below: 100, isShared: true), ending: 100).keys
        == ["inside:opencode:a"])
    #expect(
      try proposal(window.serving(below: 100), ending: 100).keys
        == ["inside:opencode:a", "mayEnd:opencode"])
  }

  /// OpenCode lets go of the service it has started itself, not of one that was typed into a shell.
  @Test(arguments: [false, true])
  func `the shared service that was started in a shell may end with the window around it`(
    alone: Bool
  ) throws {
    let scene = VerdictRulesTests.restingWindow.with {
      $0.processes.append(.make(200, parent: 100, path: "/bin/zsh"))
    }.serving(below: 200, isShared: true)

    #expect(try proposal(scene, ending: 100, alone: alone).keys.contains("mayEnd:opencode"))
  }

  @Test func `a tool the service runs for nobody in particular may be needed by any of them`()
    throws
  {
    let scene = Self.service(.idle, .working, more: .make(201, parent: 200, path: "/opt/bin/gopls"))

    let proposal = try proposal(scene, ending: 201)

    #expect(proposal.title == "End \"gopls\"?")
    #expect(proposal.message == "Language server in the shared OpenCode service. Idle for 3h 2m.")
    #expect(
      proposal.cautions.filter { $0.key != "comesBack" } == [
        Caution(
          key: "serves:opencode",
          text: "It is part of the OpenCode service, and 2 Sessions run in that.")
      ])
    #expect(
      try self.proposal(
        Self.service(more: .make(201, parent: 200, path: "/opt/bin/worker")), ending: 201
      ).cautions.isEmpty)
  }
}
