import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What the shared server of OpenCode runs, and for which conversation. Every conversation here is
/// made up.
struct OpenCodeServiceTests {
  typealias Scene = OpenCodeScene

  static let (first, second) = (
    "00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000002"
  )

  /// Where the desktop application keeps its copy of the program.
  static let desktop = "/Users/me/Library/Application Support/ai.opencode.desktop/cli/9.9.9-arm64"

  let scene: OpenCodeScene
  var home: OpenCodeHome { scene.home }
  /// It shows `ses_a`, and was the first to need the shared server.
  let window = OpenCodeScene.window(10, ["--session", "ses_a"])
  let service = OpenCodeScene.service(20, below: 10)
  let terminals = OpenCodeScene.terminals(21, below: 20)

  init() throws {
    scene = try OpenCodeScene()
    try home.add("ses_a", busy: 200, idle: 300)
    try home.add("ses_b", in: "/work/beta", busy: 200, idle: 300)
    try home.add("ses_agent", parent: "ses_b", in: "/work/beta", busy: 210, idle: 220)
  }

  func read(_ processes: ProcessRecord..., remembering memory: Memory = .empty) -> HarnessReading {
    scene.read([window, service, terminals] + processes, remembering: memory)
  }

  func branches(_ reading: HarnessReading, _ session: String) -> [Int32]? {
    reading.session(session)?.branches.map(\.pid).sorted()
  }

  /// npm calls the file `.exe` on every system, Nix hides it behind a starter, and OpenCode starts
  /// its servers by the file. The desktop application has a copy of the program that goes by another
  /// name, and so has the build that runs on Node. The command was called `opencode2` once.
  @Test(arguments: [
    "/opt/bin/opencode", "/opt/lib/node_modules/@opencode/cli/bin/opencode.exe",
    "/opt/lib/node_modules/opencode-ai/bin/opencode.exe", "\(desktop)/opencode-cli",
    "\(desktop)/opencode-cli.exe", "\(desktop)/opencode-cli-dev",
    "\(desktop)/opencode-cli-dev.exe", "/nix/store/abc-opencode-2.7.0/bin/.opencode-wrapped",
    "/opt/lib/node_modules/@opencode/cli-node/bin/opencode2-node.exe", "/opt/bin/opencode2",
  ])
  func `the servers of an OpenCode are found wherever that came from`(file: String) {
    let window = ProcessRecord.make(10, path: file, arguments: ["opencode"])
    let own = ProcessRecord.make(
      11, parent: 10, path: file, arguments: [file, "serve", "--stdio"], terminal: false)
    let service = ProcessRecord.make(
      20, parent: 10, path: file, arguments: [file, "serve", "--service"], terminal: false)

    let found = OpenCodeProcesses(.of(window, own, service))

    #expect(found.windows.map(\.process.pid) == [10])
    #expect(found.windows.first?.server?.pid == 11)
    #expect(found.engines == [Engine(root: service.key, harness: .openCode, comesBack: true)])
  }

  @Test(arguments: ["opencode-cli", "opencode-cli-dev"])
  func `the service the desktop application has started works for everybody`(program: String) throws
  {
    try home.add("ses_c", in: "/work/gamma", busy: 900, written: 990, claimed: 900)
    try home.setClaudeSession(Self.first, of: "ses_c")
    let file = "\(Self.desktop)/\(program)"
    let service = ProcessRecord.make(
      20, parent: 90, path: file, arguments: [file, "serve", "--service"], cwd: "/", terminal: false
    )
    var memory = Memory.empty

    let reading = scene.look(
      [
        Scene.app(90), service, terminals, Scene.window(10, ["--session", "ses_a"]),
        Scene.shell(40, below: 21), Scene.tool(41, below: 40, for: "ses_agent"),
        Scene.claude(30, "--resume", Self.first, below: 20), Scene.shell(32, below: 30),
        // It has let go of this one.
        Scene.tool(50, for: "ses_c"),
      ], remembering: &memory)

    // Claude Code in there is no Session, whatever works there works, and nothing is left behind.
    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b", "ses_c"])
    #expect(reading.sessions.map(\.state) == [.idle, .idle, .working])
    #expect(reading.inventory.session(owning: 41)?.id.value == "ses_b")
    #expect(reading.inventory.session(owning: 32)?.id.value == "ses_c")
    #expect(reading.inventory.session(owning: 50)?.id.value == "ses_c")
    #expect(reading.engines.first?.processes.map(\.process.pid) == [20, 21])
    // Whoever ends the application or slows it down leaves all of that alone.
    #expect(reading.tree.descendants(of: 90) == [])
  }

  // MARK: Branches

  @Test func `a tool in the shared server is its conversation's, with a window or without`() {
    // The shell above a tool tells nobody whose it is, and what runs the shells works for all.
    let reading = read(
      Scene.shell(30, below: 21), Scene.tool(31, below: 30, for: "ses_a"),
      Scene.shell(40, below: 21), Scene.tool(41, below: 40, for: "ses_agent"),
      Scene.tool(50, below: 20, for: "ses_b"))

    #expect(branches(reading, "ses_a") == [30])
    #expect(branches(reading, "ses_b") == [40, 50])
    #expect(reading.session("ses_a")?.root == window.key)
    #expect(reading.session("ses_a")?.engines == [service.key])
    #expect(reading.session("ses_b")?.root == service.key)
    #expect(reading.session("ses_b")?.ownsRoot == false)
    #expect(reading.engines == [Engine(root: service.key, harness: .openCode, comesBack: true)])
  }

  @Test func `whoever looks finds each process where it belongs`() throws {
    var memory = Memory.empty
    let processes = [
      window, service, terminals, Scene.shell(30, below: 21),
      Scene.tool(31, below: 30, for: "ses_a"), Scene.shell(40, below: 21),
      Scene.tool(41, below: 40, for: "ses_agent"), Scene.tool(51, below: 20),
    ]

    let inventory = scene.look(processes, remembering: &memory).inventory

    #expect(inventory.session(owning: 10)?.processes.map(\.process.pid) == [10, 30, 31])
    #expect(inventory.session(owning: 41)?.id.value == "ses_b")
    #expect(inventory.session(owning: 41)?.processes.map(\.process.pid) == [40, 41])
    #expect(inventory.engines.first?.processes.map(\.process.pid) == [20, 21, 51])
    #expect(inventory.unattributed.isEmpty)
  }

  @Test func `a window with a server of its own has branches in the shared one too`() {
    // Somebody went on with the conversation from a phone.
    let reading = scene.read([
      Scene.window(10, ["--session", "ses_a"]), Scene.server(11, of: 10), Scene.service(20),
      Scene.tool(12, below: 11, for: "ses_a"), Scene.tool(31, below: 20, for: "ses_a"),
    ])

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(branches(reading, "ses_a") == [31])
    #expect(reading.session("ses_a")?.engines.map(\.pid) == [20])
  }

  @Test func `a window with a server of its own and nothing elsewhere needs no engine`() {
    let reading = scene.read([
      Scene.window(10, ["--session", "ses_a"]), Scene.server(11, of: 10), Scene.service(20),
    ])

    #expect(reading.session("ses_a")?.engines == [])
    #expect(reading.session("ses_a")?.branches == [])
  }

  @Test func `what the server got from whoever started it tells nothing`() {
    // An agent of `ses_b` started it, and everything it starts for all of them has that marker.
    let markers = [Scene.marker: "ses_agent", Scene.claudeMarker: Self.first]
    let service = Scene.window(20, ["serve", "--service"], markers: markers)
    let shared = ProcessRecord.make(
      22, parent: 20, path: "/opt/bin/search-mcp", terminal: false, markers: markers)

    let reading = scene.read([
      window, service, shared, Scene.tool(31, below: 20, for: "ses_a"),
    ])

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(branches(reading, "ses_a") == [31])
  }

  @Test func `a shell is of the conversation that something ran for in it first`() {
    let reading = read(
      Scene.shell(30, below: 21), Scene.tool(31, below: 30, for: "ses_b", at: 60),
      Scene.tool(32, below: 30, for: "ses_a", at: 50),
      Scene.tool(33, below: 30, for: "ses_a", at: 52),
      Scene.tool(34, below: 30, for: "ses_b", at: 55))

    #expect(branches(reading, "ses_a") == [30])
    #expect(branches(reading, "ses_b") == [31, 34])
  }

  @Test func `a conversation that runs something of another one keeps what is its own`() {
    let reading = read(
      Scene.shell(30, below: 21), Scene.tool(31, below: 30, for: "ses_a"),
      Scene.shell(32, below: 31), Scene.tool(33, below: 32, for: "ses_b"))

    #expect(branches(reading, "ses_a") == [30])
    #expect(branches(reading, "ses_b") == [32])
  }

  @Test func `a window that was opened in a branch is a Session of its own`() throws {
    var memory = Memory.empty
    let processes = [
      window, service, terminals, Scene.shell(30, below: 21),
      Scene.tool(31, below: 30, for: "ses_a"),
      Scene.window(60, ["run", "--session", "ses_b"], below: 30, markers: [Scene.marker: "ses_a"]),
      Scene.server(61, of: 60), Scene.tool(62, below: 61, for: "ses_b"),
    ]

    let reading = scene.look(processes, remembering: &memory)

    #expect(reading.sessions.map(\.id.value).sorted() == ["ses_a", "ses_b"])
    #expect(
      reading.inventory.session(owning: 10)?.processes.map(\.process.pid) == [10, 30, 31])
    #expect(
      reading.inventory.session(owning: 62)?.processes.map(\.process.pid) == [60, 61, 62])
    #expect(reading.sessions.first { $0.id.value == "ses_b" }?.branches == [])
  }

  @Test func `the shell a window was opened in is of whoever opened it, not of what it shows`()
    throws
  {
    try home.add("ses_c", busy: 200, idle: 300)
    // The first was opened for `ses_a`, the other by a person in a terminal beside all of them.
    let opened = Scene.window(60, ["-s", "ses_b"], below: 30, markers: [Scene.marker: "ses_a"])
    let beside = Scene.window(70, ["-s", "ses_c"], below: 40)
    var memory = Memory.empty

    // Once it was seen, what it shows is remembered.
    for _ in 1...2 {
      let inventory = scene.look(
        [
          service, terminals, Scene.shell(30, below: 21), opened, Scene.shell(40, below: 21),
          beside,
        ],
        remembering: &memory
      ).inventory
      #expect(inventory.session(owning: 30)?.id.value == "ses_a")
      #expect(inventory.session(owning: 60)?.processes.map(\.process.pid) == [60])
      #expect(inventory.session(owning: 70)?.processes.map(\.process.pid) == [70])
      #expect(inventory.engines.first?.processes.map(\.process.pid) == [20, 21, 40])
    }
  }

  @Test func `what runs the shells goes on for the next server when the first one is replaced`() {
    // An update ends the server and keeps the shells of everybody.
    let kept = Scene.terminals(21, below: 1)
    let next = Scene.service(25, at: 900)

    let reading = scene.read([
      window, next, kept, Scene.shell(40, below: 21), Scene.tool(41, below: 40, for: "ses_b"),
    ])

    #expect(branches(reading, "ses_b") == [40])
    #expect(reading.session("ses_b")?.root == next.key)
    #expect(reading.parents == [21: 25])
    #expect(read().parents == [:])
  }

  @Test func `what runs the shells is nobody's, whoever started it and whatever is remembered`() {
    // An agent of `ses_b` started the server before this one, and nobody knew better until now.
    let markers = [Scene.marker: "ses_agent"]
    let kept = Scene.terminals(21, below: 1, markers: markers)
    var memory = Memory.empty
    memory.lineage[kept.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "ses_b"), project: Project(root: "/work/beta"))
    let next = Scene.service(25, at: 900)
    // A terminal somebody opened beside all conversations has whatever that has.
    let beside = Scene.tool(41, below: 40, for: "ses_agent")

    let inventory = scene.look(
      [
        window, next, kept, Scene.shell(40, below: 21), beside, Scene.shell(30, below: 21),
        Scene.tool(31, below: 30, for: "ses_a"),
      ], remembering: &memory
    ).inventory

    #expect(inventory.engines.first?.processes.map(\.process.pid) == [25, 21, 40, 41])
    #expect(inventory.session(owning: 31)?.processes.map(\.process.pid) == [10, 30, 31])
    #expect(inventory.session(owning: 41) == nil)
  }

  @Test func `whoever ends the server ends the shells it took over`() {
    var memory = Memory.empty
    let processes = [
      Scene.service(25, at: 900), Scene.terminals(21, below: 1), Scene.shell(40, below: 21),
    ]

    let reading = scene.look(processes, remembering: &memory)

    #expect(reading.engines.first?.processes.map(\.process.pid) == [25, 21, 40])
    #expect(reading.tree.descendants(of: 25).map(\.pid).sorted() == [21, 40])
  }

  @Test func `a server started by hand takes over no shells`() {
    let kept = Scene.terminals(21, below: 1)
    let byHand = Scene.window(25, ["serve"], in: "/home/someone", at: 900)

    #expect(scene.read([kept, byHand]).parents == [:])
    #expect(scene.read([kept, byHand, service]).parents == [21: 20])
  }

  // MARK: Claude Code in a server

  @Test func `Claude Code a server runs is a tool of its conversation`() throws {
    try home.setClaudeSession(Self.first, of: "ses_agent")
    let served = Scene.claude(30, "-p", "--session-id", Self.first, below: 20)
    let ofWindow = Scene.claude(13, "--resume", Self.second, below: 12)
    var memory = Memory.empty
    let processes = [
      window, service, served, Scene.shell(32, below: 30), Scene.window(11, []),
      Scene.server(12, of: 11), ofWindow,
    ]

    let reading = scene.look(processes, remembering: &memory)

    #expect(scene.read(processes).tools == [served.key, ofWindow.key])
    #expect(reading.sessions.map(\.id.value).sorted() == ["pid-11", "ses_a", "ses_b"])
    #expect(reading.inventory.session(owning: 32)?.id.value == "ses_b")
    #expect(reading.inventory.session(owning: 13)?.id.value == "pid-11")
  }

  @Test func `Claude Code somebody started in a shell of a conversation is a Session`() throws {
    // In the shared server, and in that of a window.
    let start = [
      Scene.claude(33, "--session-id", Self.first, below: 30, terminal: true, for: "ses_a"),
      Scene.claude(63, "--session-id", Self.second, below: 62, terminal: true, for: "ses_b"),
    ]
    for (claude, session) in zip(start, [Self.first, Self.second]) {
      try home.scratch.file(
        ".claude/sessions/\(claude.pid).json",
        #"{"pid":\#(claude.pid),"sessionId":"\#(session)","status":"idle"}"#)
    }
    var memory = Memory.empty
    let processes = [
      window, service, terminals, Scene.shell(30, below: 21), start[0],
      Scene.window(60, ["-s", "ses_b"], in: "/work/beta"), Scene.server(61, of: 60),
      Scene.shell(62, below: 61), start[1],
      // What each of them left running has the marker of the conversation as well.
      Scene.tool(50, for: "ses_a", claude: Self.first),
      Scene.tool(51, for: "ses_b", claude: Self.second),
    ]

    let reading = scene.look(processes, remembering: &memory)

    #expect(scene.read(processes).tools == [])
    #expect(
      reading.sessions.map(\.id.value).sorted() == [Self.first, Self.second, "ses_a", "ses_b"])
    #expect(reading.inventory.session(owning: 50)?.processes.map(\.process.pid) == [33, 50])
    #expect(reading.inventory.session(owning: 51)?.processes.map(\.process.pid) == [63, 51])
    // No conversation claims what is that Session's.
    for id in ["ses_a", "ses_b"] {
      #expect(reading.sessions.first { $0.id.value == id }?.markers[Scene.claudeMarker] == nil)
    }
  }

  @Test func `one the database does not know yet is the server's until it does`() throws {
    // It takes the plugin some seconds to note which session it has begun.
    try home.add("ses_c", busy: 990, claimed: 990)
    let processes = [
      window, service, Scene.claude(30, "--session-id", Self.first, below: 20, at: 995),
      Scene.tool(50, claude: Self.first),
    ]
    var memory = Memory.empty

    let before = scene.look(processes, at: 1000, remembering: &memory)
    #expect(before.sessions.map(\.id.value) == ["ses_a", "ses_c"])
    #expect(before.engines.first?.processes.map(\.process.pid) == [20, 30])
    // What it started and let go is nobody's yet, and not left behind.
    #expect(before.inventory.projects.flatMap(\.loose).map(\.isOwnerUnknown) == [true])

    try home.setClaudeSession(Self.first, of: "ses_c")
    let after = scene.look(processes, at: 1010, remembering: &memory)
    #expect(after.inventory.session(owning: 30)?.id.value == "ses_c")
    #expect(after.inventory.session(owning: 50)?.id.value == "ses_c")
    #expect(after.engines.first?.processes.map(\.process.pid) == [20])
  }

  @Test func `it keeps its conversation when the database has forgotten what it goes on in`()
    throws
  {
    try home.setClaudeSession(Self.first, of: "ses_b")
    let processes = [
      window, service, Scene.claude(30, "--resume", Self.first, below: 20),
      Scene.tool(50, claude: Self.first),
    ]
    var memory = Memory.empty
    scene.look(processes, at: 1000, remembering: &memory)
    try home.setClaudeSession(Self.second, of: "ses_b")

    // Whoever looks for the first time now, such as the command line tool, has only memory.
    let reading = OpenCodeScene(sharing: home).look(processes, at: 9000, remembering: &memory)

    #expect(
      reading.inventory.session(owning: 30)?.processes.map(\.process.pid) == [30, 50])
    #expect(reading.inventory.session(owning: 30)?.id.value == "ses_b")
    #expect(
      reading.inventory.session(owning: 30)?.session.markers[Scene.claudeMarker]
        == [Self.first, Self.second])
    #expect(reading.unknownMarkers == [:])
  }

  @Test func `what version 0-1-1 took Claude Code in a server for does not count`() {
    var memory = Memory.empty
    let served = Scene.claude(30, "--resume", Self.first, below: 20)
    memory.lineage[served.key] = Memory.Lineage(
      session: SessionID(harness: .claudeCode, value: Self.first),
      project: Project(root: "/work/alpha"))

    let reading = scene.look([window, service, served], remembering: &memory)

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(reading.engines.first?.processes.map(\.process.pid) == [20, 30])
  }

  // MARK: A database that cannot be read

  @Test func `without the database what the server runs stays with the server`() throws {
    let processes = [
      window, service, terminals, Scene.shell(40, below: 21),
      Scene.tool(41, below: 40, for: "ses_b"), Scene.claude(30, below: 20),
      Scene.tool(50, for: "ses_b"),
    ]
    var memory = Memory.empty
    scene.look(processes, at: 1000, remembering: &memory)
    try FileManager.default.removeItem(at: home.folder)

    let reading = scene.look(processes, at: 1010, remembering: &memory)

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(reading.engines.first?.processes.map(\.process.pid) == [20, 21, 30, 40, 41])
    let loose = reading.inventory.projects.flatMap(\.loose)
    #expect(loose.map(\.process.pid) == [50])
    #expect(loose.allSatisfy { $0.isOwnerUnknown && !$0.isOrphan })
  }
}
