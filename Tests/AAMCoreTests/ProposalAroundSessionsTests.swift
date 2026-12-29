import AAMCore
import Foundation
import Testing

/// What a person is told of a Session that runs in what ends and does not end itself. That is no
/// promise: a terminal hangs up on whatever its shell has left in the foreground, a terminal server
/// closes every terminal it holds, and npm hands on that it was asked to exit.
struct ProposalAroundSessionsTests {
  typealias Scene = VerdictScene
  typealias Rules = VerdictRulesTests

  static let npm = ProcessRecord.make(
    60, parent: 90, path: Rules.node, arguments: ["npm", "exec", "claude"])
  /// What a Session was started from.
  static let starters: [ProcessRecord] = [
    .make(60, parent: 80, path: "/bin/zsh", ignoresPoliteRequest: true),
    .make(60, path: "/opt/bin/tmux", arguments: ["tmux"]), npm,
  ]
  static let mayEnd = "The Session \"Checkout redesign\" runs in it and may end too."
  static let mayClose =
    "A window of the Session \"Checkout redesign\" runs in it and may close too."

  static func window(_ pid: Int32 = 100, below parent: Int32) -> ProcessRecord {
    .make(pid, parent: parent, path: "/opt/bin/claude", cwd: Scene.storefront, terminal: true)
  }

  /// A Session with a server in its tree, right below one of those.
  static func scene(
    _ state: SessionState = .working, below starter: ProcessRecord = npm
  ) -> Scene {
    Scene.session(state, Rules.server).with {
      $0.processes[2] = window(below: starter.pid)
      $0.processes.append(starter)
    }
  }

  static func session(_ state: SessionState = .working, windows others: ProcessRecord...) -> Session
  {
    .make(
      "a", root: Scene.window, project: Scene.storefront, title: "Checkout redesign", state: state,
      lastActivity: Scene.now, resume: "claude --resume a", otherWindows: others)
  }

  /// What is asked before one process ends alone.
  func dialog(_ scene: Scene, ending pid: Int32 = 60) throws -> CleanupProposal {
    try #require(scene.proposal(ending: pid, alone: true))
  }

  @Test(arguments: starters)
  func `whoever ends only what a Session runs in is told of that Session`(
    starter: ProcessRecord
  ) throws {
    let dialog = try dialog(Self.scene(below: starter))

    #expect(dialog.signalled == [60])
    #expect(dialog.text("mayEnd:claude-code:a") == Self.mayEnd)
    #expect(
      dialog.text("working:claude-code:a")
        == "The Session \"Checkout redesign\" is working right now.")
    #expect(dialog.resume.map(\.command) == ["claude --resume a"])
  }

  @Test func `of a Session that ends for sure nothing is in doubt`() throws {
    let keys = try #require(Self.scene().proposal(ending: 60)).keys

    #expect(keys == ["inside:claude-code:a", "working:claude-code:a"])
  }

  @Test func `of many Sessions the dialog says that in short`() throws {
    let scene = Self.scene(.idle).with { scene in
      for number in 1...3 {
        let window = Self.window(110 + Int32(number), below: 60)
        scene.processes.append(window)
        scene.sessions.append(
          .make(
            "b\(number)", root: window, project: Scene.storefront, title: "Task \(number)",
            state: number == 1 ? .waiting : .idle, resume: "claude --resume b\(number)"))
      }
    }

    let dialog = try dialog(scene)

    #expect(dialog.keys.filter { $0.hasPrefix("mayEnd:") }.count == 4)
    #expect(
      dialog.sentences == [
        "4 Sessions run in it and may end too: \"Checkout redesign\", \"Task 1\", \"Task 2\" and 1 "
          + "more.",
        "The Session \"Task 1\" is waiting for your answer.",
      ])
    #expect(dialog.resume.count == 4)
  }

  // MARK: Those that go on elsewhere

  @Test func `a Session with another window may only lose this one`() throws {
    func scene(isOpen: Bool) -> Scene {
      let other = ProcessRecord.make(300, path: "/opt/bin/claude", zombie: !isOpen)
      return Self.scene().with {
        $0.processes.append(other)
        $0.sessions = [Self.session(windows: other)]
      }
    }

    let open = try dialog(scene(isOpen: true))

    #expect(open.text("mayEnd:claude-code:a") == Self.mayClose)
    #expect(open.resume.isEmpty)
    // One that has ended and was not collected yet is none any more.
    #expect(try dialog(scene(isOpen: false)).text("mayEnd:claude-code:a") == Self.mayEnd)
  }

  @Test func `a Session goes on in the shared service without its window`() throws {
    let dialog = try dialog(ProposalOfSessionTests.connected(.working, running: false), ending: 90)

    #expect(
      dialog.cautions == [
        Caution(key: "mayEnd:opencode:a", text: Self.mayClose),
        Caution(
          key: "working:opencode:a", text: "The Session \"Checkout redesign\" is working right now."
        ),
      ])
    // The conversation goes on, and a person needs another window for it.
    #expect(dialog.resume.map(\.command) == ["opencode --session a"])
  }

  @Test func `a window that may show another conversation offers to reopen both`() throws {
    let dialog = try dialog(ProposalOfSessionTests.window("Fix the login"), ending: 90)

    #expect(dialog.keys == ["mayEnd:opencode:a", "mayShow:opencode:a"])
    #expect(dialog.resume.map(\.command) == ["opencode --session a", "opencode --session b"])
  }

  // MARK: What is between them

  /// It belongs to root, so it is left alone, with everything below it.
  @Test func `a Session below something that has to stay may end all the same`() throws {
    let scene = Self.scene().with {
      $0.processes[2] = Self.window(below: 61)
      $0.processes.append(.make(61, parent: 60, path: "/usr/bin/sudo", user: 0))
    }

    let dialog = try #require(scene.proposal(ending: 60))

    #expect(dialog.signalled == [60])
    #expect(dialog.text("mayEnd:claude-code:a") == Self.mayEnd)
    #expect(dialog.resume.map(\.command) == ["claude --resume a"])
  }

  @Test func `a Session in an engine that ends alone may end too`() throws {
    let scene = Rules.engineWithGuest.with {
      $0.processes = [Rules.opencode, Self.window(below: 200)]
      $0.sessions = [Self.session()]
    }

    let dialog = try dialog(scene, ending: 200)

    #expect(dialog.keys == ["serves:opencode", "mayEnd:claude-code:a"])
    #expect(dialog.resume.map(\.command) == ["claude --resume a"])
  }

  /// PM2 stops the engine it has started, and the Session is in there.
  @Test func `so may one in an engine that what ends has started`() throws {
    let scene = Scene(processes: [Rules.pm2, Self.window(below: 300)]).serving(0, below: 60).with {
      $0.sessions = [Self.session()]
    }

    let dialog = try dialog(scene)

    #expect(dialog.text("mayEnd:claude-code:a") == Self.mayEnd)
    #expect(dialog.keys.contains("mayEnd:opencode"))
  }

  @Test func `a window that has ended and was not collected yet is not in there any more`() throws {
    let closed = ProcessRecord.make(300, parent: 60, path: "/opt/bin/claude", zombie: true)
    let scene = Rules.secondWindow(closed, Self.npm)

    #expect(try dialog(scene).cautions.isEmpty)
    #expect(try #require(scene.verdict(of: 60)).reason.contains("Session") == false)
  }
}
