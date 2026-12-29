import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// A person can work with OpenCode in an editor, such as Zed or one of JetBrains. That starts
/// `opencode acp`, which has a server of its own, holds any number of conversations of any folder
/// and tells nobody which. Every conversation here is made up.
struct OpenCodeEditorTests {
  typealias Scene = OpenCodeScene

  static let hour = 3600.0
  /// When somebody looks.
  static let now = 10 * hour
  static let claude = "00000000-0000-4000-8000-000000000001"

  static let editor = ProcessRecord.make(
    5, path: "/Applications/Zed.app/Contents/MacOS/zed", cwd: "/", terminal: false)
  static let acp = Scene.acp(10, below: 5)
  static let server = Scene.server(20, of: 10)
  static let running = [editor, acp, server]

  let scene: OpenCodeScene
  var home: OpenCodeHome { scene.home }

  init() throws {
    scene = try OpenCodeScene()
  }

  /// Everything the app calls Stale, and everything that a rule of its own would watch.
  private func stale(_ reading: Reading, _ memory: Memory) -> [Int32] {
    let now = reading.snapshot.takenAt
    let (rules, launch) = (StalenessRules(ownUser: 501), LaunchState(readAt: now))
    let told = rules.findings(in: reading, memory: memory, launch: launch, now: now)
    let watched = rules.candidates(
      for: Set(CleanupRule.allCases), in: reading, memory: memory, launch: launch, now: now
    ).findings
    return Set((told + watched).flatMap(\.processes)).map(\.pid).sorted()
  }

  // MARK: What may be open

  /// Two conversations of different folders that were over long ago. Each has left something running.
  static let left = [
    Scene.tool(50, for: "ses_a"), Scene.tool(51, for: "ses_b", in: "/work/beta"),
  ]

  private func addConversations() throws {
    try home.add("ses_a", busy: 100, idle: 200)
    try home.add("ses_b", in: "/work/beta", busy: 100, idle: 200)
  }

  /// Also in the moment in which it has no server yet.
  @Test(arguments: [running, [editor, acp]])
  func `while it runs nothing of any conversation is left behind`(running: [ProcessRecord]) throws {
    try addConversations()
    var memory = Memory.empty

    let reading = scene.look(running + Self.left, at: Self.now, remembering: &memory)

    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    #expect(reading.sessions.allSatisfy { !$0.ownsRoot && $0.state == .idle })
    #expect(reading.sessions.map(\.isOpenInApp) == [false, false])
    #expect(
      Set(reading.sessions.map(\.cannotEndReason)) == [
        "It has no window of its own, and may be open in an editor. Its processes can be ended one "
          + "by one."
      ])
    #expect(stale(reading, memory) == [])
  }

  /// Whoever asks for the login or for help has no conversation open.
  @Test(arguments: [
    [Scene.service(21)], [Scene.service(21), Scene.acp(10, "--login", below: 5)],
    [Scene.service(21), Scene.acp(10, "--help", below: 5)],
  ])
  func `without it all of that is left behind`(running: [ProcessRecord]) throws {
    try addConversations()
    var memory = Memory.empty

    let reading = scene.look(
      [Self.editor] + running + Self.left, at: Self.now, remembering: &memory)

    #expect(reading.sessions == [])
    #expect(reading.engines.map(\.engine.root.pid) == [21])
    #expect(stale(reading, memory) == [50, 51])
  }

  @Test func `the desktop application may have it open as well, or surely has`() throws {
    try addConversations()
    try home.openInApp("ses_a")
    let processes = Self.running + [Scene.app(), Scene.service(21)] + Self.left
    func reasons() -> [String?] {
      scene.read(processes, at: Self.now).sessions.map(\.cannotEndReason)
    }

    let end = "Its processes can be ended one by one."
    #expect(
      reasons() == [
        "It is open in the OpenCode app, together with other conversations. \(end)",
        "It has no window of its own, and may be open in an editor. \(end)",
      ])
    try home.updateApp()
    let both = "It has no window of its own, and may be open in the OpenCode app or in an editor."
    #expect(reasons() == ["\(both) \(end)", "\(both) \(end)"])
  }

  /// The editor may have been opened in a shell of `ses_a`, and then all of this carries that.
  @Test(arguments: [[:], [Scene.marker: "ses_a"]])
  func `a conversation that has nothing running does not turn up because of it`(
    markers: [String: String]
  ) throws {
    try addConversations()
    let (acp, server) = (
      Scene.acp(10, below: 5, markers: markers), Scene.server(20, of: 10, markers: markers)
    )

    for running in [[Self.editor, acp, server], [Self.editor, acp]] {
      let reading = scene.read(running, at: Self.now)
      #expect(reading.sessions == [])
      #expect(reading.unknownMarkers == [:])
    }
  }

  // MARK: Its server

  @Test func `it works for several conversations and does not come back`() throws {
    try home.add("ses_a", title: "Rate limiter", busy: 900, written: 990, claimed: 900)
    try home.add("ses_b", in: "/work/beta", busy: 950, written: 990, claimed: 950)
    try home.setClaudeSession(Self.claude, of: "ses_b")
    // Claude Code notes each of its sessions here, also one that a server has asked for.
    try home.scratch.file(
      ".claude/sessions/40.json",
      #"{"pid":40,"sessionId":"\#(Self.claude)","cwd":"/work/beta","status":"busy"}"#)
    var memory = Memory.empty

    let reading = scene.look(
      Self.running + [
        Scene.shell(30, below: 20), Scene.tool(31, below: 30, for: "ses_a"),
        Scene.claude(40, "--resume", Self.claude, below: 20), Scene.shell(41, below: 40),
        // It runs this one for all of them.
        Scene.tool(60, below: 20),
      ], remembering: &memory)

    #expect(
      reading.engines.map(\.engine)
        == [Engine(root: Self.acp.key, harness: .openCode, comesBack: false)])
    #expect(reading.engines.first?.processes.map(\.process.pid) == [10, 20, 60])
    // Both are at work, and neither has a window.
    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    for session in reading.sessions {
      #expect(session.state == .working)
      #expect(!session.ownsRoot && session.engines == [Self.acp.key])
    }
    #expect(
      reading.inventory.session(owning: 31)?.processes.map(\.process.pid) == [30, 31])
    // Claude Code in there is no Session of its own, and belongs to its conversation.
    #expect(reading.inventory.session(owning: 41)?.id.value == "ses_b")
    #expect(reading.inventory.session(owning: 40)?.processes.map(\.process.pid) == [40, 41])
  }

  /// Zed was opened in the shell of a window here, so the window started all of it.
  @Test func `it is not the server of the window that has started the editor`() throws {
    try home.add("ses_a", busy: 200, idle: 300)
    try home.add("ses_b", in: "/work/beta", busy: 900, written: 990, claimed: 900)
    let markers = [Scene.marker: "ses_a"]
    var memory = Memory.empty
    let processes = [
      Scene.window(1, ["--session", "ses_a", "--standalone"], below: 0), Scene.server(2, of: 1),
      Scene.tool(3, below: 2, for: "ses_a"), Scene.tool(4, below: 3, for: "ses_a"),
      Scene.acp(10, below: 4, markers: markers), Scene.server(20, of: 10, markers: markers),
      Scene.tool(30, below: 20, for: "ses_b", in: "/work/beta"),
    ]

    let reading = scene.look(processes, remembering: &memory)

    #expect(reading.sessions.map(\.id.value).sorted() == ["ses_a", "ses_b"])
    #expect(reading.inventory.session(owning: 1)?.processes.map(\.process.pid) == [1, 2, 3, 4])
    #expect(reading.inventory.session(owning: 1)?.session.engines == [])
    #expect(reading.engines.first?.processes.map(\.process.pid) == [10, 20])
    #expect(reading.inventory.session(owning: 30)?.id.value == "ses_b")
  }

  /// It has a password that only `opencode acp` knows.
  @Test func `no window is connected to it`() throws {
    try home.add("ses_a", busy: 200, idle: 300)
    let window = Scene.window(12, ["--server", "http://localhost:4096", "--session", "ses_a"])
    func session(_ more: ProcessRecord...) throws -> Session {
      try #require(scene.read(Self.running + [window] + more).session("ses_a"))
    }

    // What waits for it at that address is no server of this Mac, as without the editor.
    let elsewhere = try session()
    #expect(elsewhere.state == .unknown)
    #expect(elsewhere.engines == [] && elsewhere.resumeCommand == nil)

    let byHand = Scene.window(22, ["serve"], in: "/home/someone")
    #expect(try session(byHand).state == .idle)
    #expect(try session(byHand).engines == [byHand.key])
    // Nor is one that was not told where its server is.
    #expect(
      scene.read(Self.running + [Scene.window(12, ["-s", "ses_a"]), Scene.service(21)])
        .session("ses_a")?.engines.map(\.pid) == [21])
  }

  // MARK: What becomes of it

  @Test func `closing the terminal leaves work in the editor running`() throws {
    try home.add("ses_a", busy: 900, written: 990, claimed: 900)
    let window = Scene.window(40, ["--session", "ses_a"])
    let tool = Scene.tool(50, below: 20, for: "ses_a", at: 910)
    let dialog = try proposal(
      ending: window, among: Self.running + [window, Scene.service(30), tool])

    #expect(dialog.targets.map(\.process.pid) == [40])
    #expect(dialog.staysRunning.map(\.pid) == [50])
    let words = dialog.cautions.map(\.text).joined()
    #expect(words.contains("Still running in OpenCode:"))
    #expect(words.contains("goes on working in OpenCode."))
  }

  @Test func `between tool calls neither window tells which server leads the work`() throws {
    try home.add("ses_a", busy: 900, written: 990, claimed: 900)
    let window = Scene.window(40, ["--session", "ses_a"])
    let service = Scene.service(30, below: 40)
    let tools = [
      Scene.tool(50, below: 20, for: "ses_a", at: 1001),
      Scene.tool(51, below: 30, for: "ses_a", at: 1001),
    ]
    let looks: [(Double, [ProcessRecord], [ProcessRecord])] = [
      (1000, Self.running, []), (1001, Self.running, tools),
      (1002, Self.running, []), (1003, [], []),
    ]
    var memory = Memory.empty
    for (now, editor, running) in looks {
      let reading = scene.look(
        [window, service] + editor + running, at: now, remembering: &memory)
      let session = try #require(reading.inventory.session(owning: window.pid))
      if running.isEmpty { #expect(session.session.engines == [service.key]) }
      let proposer = CleanupProposer(
        reading: reading, planner: CleanupPlanner(ownUser: 501, protected: []), memory: memory,
        findings: [], groups: [], requests: [],
        facts: MachineFacts(sockets: SocketTable(), keepAwake: [], mayRunMachines: []))
      let dialog = try #require(proposer.proposal(for: .session(session.id)))
      #expect(dialog.targets.map(\.process.pid) == [40])
      #expect(dialog.staysRunning.map(\.pid).sorted() == running.map(\.pid))
      let words = dialog.cautions.map(\.text).joined()
      let place = editor.isEmpty ? "the shared OpenCode service" : "OpenCode"
      #expect(words.contains("The Session goes on working in \(place)."))
      #expect(words.contains("Still running in OpenCode:") == !running.isEmpty)
    }
  }

  /// The editor was opened in a shell of Claude Code, and that Session ended hours ago.
  @Test func `neither it nor its server is Stale while it runs, however quiet`() throws {
    try home.scratch.file(
      ".claude/sessions/40.json",
      #"{"pid":40,"sessionId":"\#(Self.claude)","cwd":"/work/alpha","status":"idle"}"#)
    let markers = [Scene.claudeMarker: Self.claude]
    let acp = Scene.acp(10, below: 6, markers: markers)
    let server = Scene.server(20, of: 10, markers: markers)
    let before = [
      ProcessRecord.make(
        6, path: "/opt/bin/nvim", terminal: false, markers: markers), acp, server,
      Scene.tool(50, claude: Self.claude), Scene.service(21),
    ]
    var memory = Memory.empty
    let first = scene.look(
      before + [Scene.claude(40, terminal: true)], at: 100, remembering: &memory)
    #expect(first.sessions.map(\.id.value) == [Self.claude])
    scene.look(before, at: 200, remembering: &memory)

    let reading = scene.look(before, at: Self.now, remembering: &memory)

    // What else that Session has left behind is, the editor as well.
    #expect(stale(reading, memory) == [6, 50])
    // The server ends with it. One that did not would be a leftover like any other.
    let after = scene.look(
      [Scene.server(20, of: 1, markers: markers), Scene.service(21)], at: Self.now + 1,
      remembering: &memory)
    #expect(stale(after, memory) == [20])
  }

  private func proposal(
    ending process: ProcessRecord, alone: Bool = false, among processes: [ProcessRecord]
  ) throws -> CleanupProposal {
    var memory = Memory.empty
    let reading = scene.look(processes, remembering: &memory)
    let proposer = CleanupProposer(
      reading: reading, planner: CleanupPlanner(ownUser: 501, protected: []), memory: memory,
      findings: [], groups: [], requests: [],
      facts: MachineFacts(sockets: SocketTable(), keepAwake: [], mayRunMachines: []))
    return try #require(
      proposer.proposal(for: .process(process.key, withWhatItStarted: !alone)))
  }

  @Test func `whoever ends it or the editor is told whose work ends with it`() throws {
    try home.add("ses_a", title: "Rate limiter", busy: 900, written: 990, claimed: 900)
    let tool = Scene.tool(30, below: 20, for: "ses_a")
    let mayEnd =
      "The OpenCode server runs in it and may end too. The Session \"Rate limiter\" runs in that "
      + "and is working."

    let ofEditor = try proposal(ending: Self.editor, among: Self.running + [tool])
    #expect(ofEditor.cautions.first { $0.key == "mayEnd:opencode" }?.text == mayEnd)
    let itself = try proposal(ending: Self.acp, among: Self.running + [tool])
    #expect(itself.title == "End the OpenCode server?")
    #expect(itself.targets.map(\.process.pid).sorted() == [10, 20, 30])
    #expect(
      itself.cautions.map(\.text) == [
        "The Session \"Rate limiter\" runs in it and is working. Its work is cut off and the tools "
          + "it started there end."
      ])

    // Its editor may as well be a program in a terminal that a person ends alone. It ends then all
    // the same, because nobody talks to it any more.
    let nvim = ProcessRecord.make(6, path: "/opt/bin/nvim")
    let below = [nvim, Scene.acp(10, below: 6), Self.server, tool]
    #expect(
      try proposal(ending: nvim, alone: true, among: below).cautions
        .first { $0.key == "mayEnd:opencode" }?.text == mayEnd)
  }
}
