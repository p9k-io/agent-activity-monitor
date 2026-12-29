import AAMCore
import Foundation
import Testing

/// What a person is asked when one process is to end, with what it has started or alone.
struct ProposalOfProcessTests {
  typealias Scene = VerdictScene

  static let vite = ProcessRecord.make(
    200, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"], cwd: Scene.storefront,
    rss: 30)
  static let esbuild = ProcessRecord.make(
    201, parent: 200, path: "/opt/bin/esbuild", cwd: Scene.storefront, rss: 10)
  static let worker = ProcessRecord.make(
    202, parent: 201, path: "/opt/bin/worker", cwd: Scene.storefront, rss: 5)

  /// A dev server in a Project that had a Session once, with two processes below it.
  static let tree = Scene.leftBehind(vite, esbuild, worker)

  func proposal(_ scene: Scene, ending pid: Int32 = 200, alone: Bool = false) throws
    -> CleanupProposal
  {
    try #require(scene.proposal(ending: pid, alone: alone))
  }

  // MARK: What ends

  @Test func `a helper below a bundled tool stays a helper after the application quits`() throws {
    let editor = ProcessRecord.make(300, path: "/Editor.app/Contents/MacOS/Editor")
    let tool = ProcessRecord.make(301, parent: 300, path: "/Editor.app/Contents/bin/indexer")
    let helper = ProcessRecord.make(302, parent: 301, path: editor.executablePath)
    let worker = ProcessRecord.make(303, parent: 302, path: "/opt/bin/worker")
    var catalog = ProgramCatalog.learned([editor, tool, helper, worker])
    let mac = Scene(processes: [tool.with(parent: 1), helper, worker])
    catalog.learn(mac.processes)
    let cleanup = CleanupProposer(
      reading: mac.reading, planner: mac.planner, memory: mac.memory, findings: [], groups: [],
      requests: [], facts: mac.facts, catalog: catalog)
    let dialog = try #require(cleanup.proposal(for: .process(helper.key, withWhatItStarted: false)))

    #expect(dialog.applications.isEmpty)
    #expect(dialog.leftToApplications.isEmpty)
    #expect(dialog.ending.map(\.id) == [helper.key])
  }

  @Test func `a process ends with what it has started`() throws {
    let proposal = try proposal(Self.tree)

    #expect(proposal.title == "End \"vite\"?")
    #expect(proposal.message == "Dev server in storefront. Idle for 3h 2m.")
    #expect(proposal.signalled == [200, 201, 202])
    #expect(proposal.memoryBytes == 45)
    #expect(proposal.cautions.isEmpty)
    #expect(proposal.canProceed)
  }

  @Test func `of a process alone, what it has started gets nothing`() throws {
    let proposal = try proposal(Self.tree, alone: true)

    #expect(proposal.title == "End only \"vite\"?")
    #expect(
      proposal.message
        == "Dev server in storefront. Idle for 3h 2m. What it started is not ended: 2 processes. "
        + "They may still exit on their own when they depend on it.")
    #expect(proposal.signalled == [200])
    #expect(proposal.ending.map(\.process.pid) == [200])
    #expect(proposal.memoryBytes == 30)
  }

  @Test func `one process that is spared is not called several`() throws {
    #expect(
      try proposal(Self.tree, ending: 201, alone: true).message
        == "Process in storefront. Idle for 3h 2m. What it started is not ended: 1 process. "
        + "It may still exit on its own when it depends on this one.")
  }

  @Test func `a process that has started nothing ends as itself`() throws {
    let proposal = try proposal(Self.tree, ending: 202, alone: true)

    #expect(proposal.title == "End \"worker\"?")
    #expect(proposal.signalled == [202])
  }

  @Test(arguments: [
    (
      IdleTime.busy(since: Scene.ago(hours: 5, minutes: 12)), " Working without a break for 5h 12m."
    ),
    (.busy(since: nil), " Working right now."),
    (.idle(since: Scene.ago(hours: 3), exactly: false), " Idle for at least 3h 0m."),
    (.notWatched, ""),
  ])
  func `the dialog says what the process does`(idle: IdleTime, text: String) throws {
    let scene = Scene(
      processes: [.make(200, path: "/opt/bin/ffmpeg")], idle: [200: idle])

    #expect(try proposal(scene).message == "Process." + text)
  }

  @Test func `where a process belongs is told in the words of a person`() throws {
    func place(_ scene: Scene, _ pid: Int32 = 200) throws -> String {
      try proposal(scene, ending: pid).message.components(separatedBy: ".")[0]
    }

    #expect(
      try place(.session(.idle, active: 2, VerdictRulesTests.server)) == "Dev server in storefront")
    #expect(
      try place(
        VerdictRulesTests.engine(runs: 0, .make(201, parent: 200, path: "/opt/bin/gopls")), 201)
        == "Language server in the shared OpenCode service")
    #expect(
      try place(Scene(processes: [Scene.terminal, Scene.shell]), 90)
        == "Process of Example Terminal")
    #expect(
      try place(VerdictRulesTests.on(Scene.item(restart: .never), VerdictRulesTests.example))
        == "Process of a background item")
    #expect(try place(Scene(processes: [VerdictRulesTests.service])) == "Process of macOS")
  }

  @Test func `a process that is gone, or whose identifier is another's by now, is not proposed`() {
    let old = ProcessRecord.Key(pid: 200, startedAt: epoch.addingTimeInterval(-60))

    #expect(Self.tree.proposal(for: .process(old, withWhatItStarted: true)) == nil)
    #expect(
      Self.tree.proposal(
        for: .process(.init(pid: 999, startedAt: epoch), withWhatItStarted: true)) == nil)
  }

  // MARK: What must stay

  @Test(arguments: VerdictRulesTests.untouchable.filter { $0.kind == .leaveIt })
  func `what must not be ended cannot be ended from the dialog`(row: VerdictRulesTests.Case) throws
  {
    for alone in [true, false] {
      let proposal = try proposal(row.scene, ending: row.pid, alone: alone)

      #expect(!proposal.canProceed)
      #expect(proposal.ending.isEmpty)
      #expect(proposal.message == row.reason)
      #expect(proposal.refused.map(\.process.pid) == [row.pid])
    }
  }

  // MARK: What it does right now

  @Test func `what is working is named, once for the whole tree`() throws {
    let scene = Self.tree.with {
      $0.idle[201] = VerdictRulesTests.busy(minutes: 1)
    }

    #expect(
      try proposal(scene).cautions == [
        Caution(key: "busy:vite", text: "esbuild is working right now.")
      ])
    let several = scene.with {
      $0.idle[200] = VerdictRulesTests.busy(minutes: 1)
      $0.idle[202] = VerdictRulesTests.seen(minutes: 1)
    }
    #expect(
      try proposal(several).cautions == [
        Caution(key: "busy:vite", text: "vite, esbuild and 1 more are working right now.")
      ])
    // What is spared may work on.
    #expect(try proposal(scene, alone: true).cautions.isEmpty)
  }

  /// The heading says since when it is idle, and nothing below may say the opposite.
  @Test func `what has just stopped working is not said to work right now`() throws {
    let scene = Self.tree.with { $0.idle[200] = VerdictRulesTests.seen(minutes: 1) }
    let several = scene.with { $0.idle[201] = VerdictRulesTests.seen(minutes: 1) }

    let proposal = try proposal(scene)

    #expect(proposal.message.contains("Idle for 1m."))
    #expect(
      proposal.cautions == [Caution(key: "busy:vite", text: "vite worked a moment ago.")])
    #expect(
      try self.proposal(several).cautions == [
        Caution(key: "busy:vite", text: "vite and esbuild worked a moment ago.")
      ])
  }

  @Test func `what has worked a few minutes ago is named as well`() throws {
    let scene = Self.tree.with {
      $0.idle[201] = VerdictRulesTests.seen(minutes: 9)
      $0.idle[202] = VerdictRulesTests.seen(minutes: 4)
    }

    #expect(
      try proposal(scene).cautions == [
        Caution(key: "recent:vite", text: "worker worked 4 min ago.")
      ])
  }

  // MARK: Who uses it

  @Test func `whoever is connected to it is named, each program once`() throws {
    let second = ProcessRecord.make(71, path: Scene.browser.executablePath)
    let scene = Self.tree.with {
      $0.processes += [Scene.browser, second]
      $0.sockets = .connecting([(70, 200), (71, 201), (202, 200)])
    }

    #expect(
      try proposal(scene).cautions == [
        Caution(key: "client:Example Browser", text: "Example Browser is connected to it.")
      ])
  }

  @Test func `somebody elsewhere and somebody nobody can name are told as well`() throws {
    let scene = Self.tree.with {
      $0.sockets = SocketTable(
        listeners: [Listener(pid: 200, port: 3000, reach: .network)],
        connections: [
          Connection(pid: 200, localPort: 3000, remotePort: 50_000, peerIsThisMac: false),
          Connection(pid: 200, localPort: 3000, remotePort: 50_001, peerIsThisMac: true),
        ])
    }

    #expect(
      try proposal(scene).cautions == [
        Caution(key: "client:", text: "Something on this Mac is connected to it."),
        Caution(key: "outside", text: "Something outside this Mac is connected to it."),
      ])
  }

  @Test func `when nobody can tell who is connected, the dialog says that`() throws {
    let unknown = Caution(
      key: "clientsUnknown", text: "macOS does not say who is connected to it.")

    #expect(try proposal(Self.tree.with { $0.sockets = nil }).cautions == [unknown])
    #expect(
      try proposal(Self.tree.with { $0.sockets = .connecting([], unreadable: [202]) }).cautions
        == [unknown])
  }

  // MARK: What it holds

  @Test func `what is in it and would be missed is told`() throws {
    let scene = Self.tree.with {
      $0.processes.append(.make(203, parent: 200, path: "/opt/bin/docker"))
      $0.processes.append(.make(204, parent: 200, path: "/opt/bin/tmux"))
      $0.keepAwake = [201]
      $0.kept = VerdictRulesTests.keeping(Self.worker)
    }

    #expect(
      try proposal(scene).cautions == [
        Caution(key: "kept:worker", text: "You chose to keep worker."),
        Caution(
          key: "containerCommand",
          text: "It runs a container, and nobody can tell whether something uses that."),
        Caution(
          key: "terminals",
          text: "It holds terminals, and nobody can tell whether somebody works in them."),
        Caution(key: "awake", text: "It keeps this Mac awake."),
      ])
  }

  @Test func `a process is kept with the whole finding it is in`() throws {
    let left = VerdictRulesTests.left
    let scene = Scene.leftBehind(left, .make(201, parent: 200, path: "/opt/bin/worker")).with {
      $0.kept = VerdictRulesTests.keeping(left)
    }

    #expect(
      try proposal(scene, ending: 201).cautions == [
        Caution(
          key: "keptAbove:node",
          text: "You chose to keep node. It started this and may end with it.")
      ])
  }

  @Test func `what may ignore the request is counted before anything is ended`() throws {
    func ignoring(_ pid: Int32, parent: Int32 = 1) -> ProcessRecord {
      .make(pid, parent: parent, path: "/opt/bin/stubborn", ignoresPoliteRequest: true)
    }
    let scene = Scene(processes: [
      ignoring(200), ignoring(201, parent: 200), .make(202, parent: 200, path: "/opt/bin/worker"),
    ])

    let proposal = try proposal(scene)

    #expect(proposal.stubborn.map(\.pid).sorted() == [200, 201])
    #expect(
      proposal.cautions == [
        Caution(
          key: "stubborn",
          text: "2 of these processes may ignore the request to exit. What still runs after 5 "
            + "seconds is ended by force.")
      ])
  }

  // MARK: Applications

  static let app = "/Applications/Example.app/Contents/MacOS/Example"

  @Test func `an application is asked to quit, whichever way a person asks for its end`() throws {
    let scene = Scene(processes: [Scene.terminal, Scene.shell])

    let proposal = try proposal(scene, ending: 80)

    #expect(proposal.title == "Quit \"Example Terminal\"?")
    #expect(
      proposal.message
        == "It is asked to quit, as with ⌘Q, and can ask about unsaved work.")
    #expect(proposal.targets.isEmpty)
    #expect(proposal.applications == [Scene.terminal.key])
    #expect(proposal.leftToApplications.map(\.pid) == [90])
    #expect(proposal.ending.map(\.process.pid) == [80, 90])
    #expect(proposal.canProceed)
    #expect(proposal.cautions.isEmpty)
    let alone = try self.proposal(scene, ending: 80, alone: true)
    #expect(alone.title == proposal.title)
    #expect(alone.ending == proposal.ending)
    #expect(alone.applications == proposal.applications)
  }

  @Test func `an application in the middle of a tree is asked to quit, and the dialog says so`()
    throws
  {
    let example = ProcessRecord.make(
      210, parent: 200, path: Self.app, rss: 1000, ignoresPoliteRequest: true)
    let helper = ProcessRecord.make(211, parent: 210, path: "/opt/bin/worker", rss: 100)

    let proposal = try proposal(Self.tree.with { $0.processes += [example, helper] })

    #expect(proposal.signalled == [200, 201, 202])
    #expect(proposal.applications == [example.key])
    #expect(proposal.leftToApplications == [helper])
    // Whoever ends it, all of it is gone.
    #expect(
      try proposal.memoryBytes == self.proposal(Self.tree).memoryBytes + 1100)
    // It is never forced, so whether it ignores a signal makes no difference.
    #expect(proposal.stubborn.isEmpty)
    #expect(
      proposal.cautions == [
        Caution(
          key: "application:Example",
          text: "Example is asked to quit, as with ⌘Q. If it stays, so does what it started.")
      ])
  }

  // MARK: Sessions

  @Test func `the Sessions that end are named, with how to reopen them`() throws {
    let scene = VerdictRulesTests.twoSessions(.idle, .working).with {
      $0.sessions[1] = .make(
        "b", root: $0.processes[3], harness: .codex, title: "Rate limiter", state: .working,
        lastActivity: Scene.now, resume: "codex resume b")
    }

    let proposal = try proposal(scene, ending: 80)

    #expect(
      proposal.message == "It is asked to quit, as with ⌘Q, and can ask about unsaved work.")
    #expect(
      proposal.cautions == [
        Caution(
          key: "inside:claude-code:a",
          text: "The Session \"Checkout redesign\" runs in it and ends with it."),
        Caution(
          key: "inside:codex:b", text: "The Session \"Rate limiter\" runs in it and ends with it."),
        Caution(
          key: "working:codex:b",
          text: "The Session \"Rate limiter\" is working right now. Ending it stops that work in "
            + "the middle."),
      ])
    #expect(proposal.resume.map(\.command) == ["claude --resume a", "codex resume b"])
  }

  @Test func `more than three Sessions are counted, and only three of them named`() throws {
    let windows = (0..<5).map {
      ProcessRecord.make(100 + $0, parent: 90, path: "/opt/bin/claude", cwd: Scene.storefront)
    }
    let scene = Scene(
      processes: [Scene.terminal, Scene.shell] + windows,
      sessions: windows.indices.map {
        .make(
          "s\($0)", root: windows[$0], title: "Task \($0)", state: $0 == 0 ? .idle : .working,
          resume: "claude --resume s\($0)")
      })

    let proposal = try proposal(scene, ending: 80)

    // Each has a key of its own, so that one more of them is noticed.
    #expect(proposal.keys.filter { $0.hasPrefix("inside:") }.count == 5)
    #expect(proposal.keys.filter { $0.hasPrefix("working:") }.count == 4)
    #expect(
      proposal.sentences == [
        "5 Sessions run in it and end with it: \"Task 0\", \"Task 1\", \"Task 2\" and 2 more.",
        "4 of these Sessions are working right now: \"Task 1\", \"Task 2\", \"Task 3\" and 1 more. "
          + "Ending them stops that work in the middle.",
      ])
    #expect(proposal.resume.count == 5)
  }

  @Test func `whoever ends the window of a Session ends that Session`() throws {
    let scene = ProposalOfSessionTests.session()

    for alone in [true, false] {
      let proposal = try proposal(scene, ending: 100, alone: alone)

      #expect(proposal.signalled == (alone ? [100] : [100, 200]))
      #expect(
        proposal.cautions == [
          Caution(
            key: "inside:claude-code:a",
            text: "This ends the whole Session \"Checkout redesign\".")
        ])
      // What it has detached goes on, and so does what a person spares.
      #expect(proposal.staysRunning.map(\.pid) == (alone ? [200, 300] : [300]))
      #expect(proposal.resume.map(\.command) == ["claude --resume a"])
    }
  }

  @Test func `one window of two closes, and the Session goes on in the other`() throws {
    let second = ProcessRecord.make(300, parent: 90, path: "/opt/bin/claude")

    let proposal = try proposal(VerdictRulesTests.secondWindow(second), ending: 300)

    #expect(
      proposal.cautions == [
        Caution(
          key: "inside:claude-code:a",
          text: "A window of the Session \"Checkout redesign\" closes. It goes on in another one."),
        // Nobody can tell which of the two windows does the work.
        Caution(
          key: "working:claude-code:a",
          text: "The Session \"Checkout redesign\" is working right now."),
      ])
    #expect(proposal.resume.isEmpty)
    #expect(proposal.staysRunning.isEmpty)
  }

  @Test func `a Session that goes on may do something about the end of its process`() throws {
    let mayContinue = Caution(
      key: "mayContinue:claude-code:a",
      text: "The Session \"Checkout redesign\" started it and may go on working when it ends.")
    func cautions(_ state: SessionState) throws -> [Caution] {
      try proposal(.session(state, active: 2, VerdictRulesTests.server)).cautions
    }

    #expect(try cautions(.idle) == [mayContinue])
    #expect(
      try cautions(.unknown) == [
        Caution(
          key: "unknown:claude-code:a",
          text: "What the Session \"Checkout redesign\" is doing cannot be told from outside."),
        mayContinue,
      ])
    #expect(
      try cautions(.working) == [
        Caution(
          key: "working:claude-code:a",
          text: "The Session \"Checkout redesign\" is working right now."), mayContinue,
      ])
    #expect(
      try cautions(.waiting) == [
        Caution(
          key: "waiting:claude-code:a",
          text: "The Session \"Checkout redesign\" is waiting for your answer."), mayContinue,
      ])
    #expect(
      try cautions(.background) == [
        Caution(
          key: "background:claude-code:a",
          text: "Work the Session \"Checkout redesign\" started is still running in the background."
        ), mayContinue,
      ])
  }

  @Test func `a tool that an engine runs for a Session is the Session's`() throws {
    let proposal = try proposal(ProposalOfSessionTests.connected(), ending: 221)

    #expect(proposal.signalled == [221])
    #expect(proposal.keys == ["mayContinue:opencode:a"])
  }

  @Test func `a terminal closes the windows on a shared service, and what is in there goes on`()
    throws
  {
    let proposal = try proposal(ProposalOfSessionTests.connected(), ending: 80)

    #expect(proposal.applications == [Scene.terminal.key])
    #expect(proposal.leftToApplications.map(\.pid) == [90, 100, 101])
    #expect(proposal.staysRunning.map(\.pid) == [220, 221, 222, 300])
    #expect(proposal.keys == ["inside:opencode:a", "onlyWindow:opencode:a"])
    #expect(
      proposal.sentences == [
        "Only the window of the Session \"Checkout redesign\" closes. The conversation stays in the "
          + "shared OpenCode service. Still running there: vite, vitest and 2 more."
      ])
    #expect(
      try self.proposal(ProposalOfSessionTests.connected(.working, running: false), ending: 80)
        .sentences == [
          "Only the window of the Session \"Checkout redesign\" closes.",
          "The Session \"Checkout redesign\" goes on working in the shared OpenCode service.",
        ])
  }
}
