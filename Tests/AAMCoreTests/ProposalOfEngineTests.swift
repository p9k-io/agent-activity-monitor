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
