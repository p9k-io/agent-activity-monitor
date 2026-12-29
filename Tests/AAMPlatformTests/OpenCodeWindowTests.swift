import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Which processes of OpenCode are windows, and which conversation each shows. Every conversation
/// here is made up.
struct OpenCodeWindowTests {
  typealias Scene = OpenCodeScene

  let scene: OpenCodeScene
  var home: OpenCodeHome { scene.home }

  init() throws {
    scene = try OpenCodeScene()
  }

  // MARK: Windows

  @Test func `a window with its own server is a Session with everything there is to tell`() throws {
    try home.add("ses_a", in: "/work/alpha", title: "Fix the login", busy: 100, idle: 200)
    let window = Scene.window(10, ["--standalone", "--session", "ses_a", "--auto"])

    let reading = scene.read([window, Scene.server(11, of: 10)])

    #expect(
      reading.sessions == [
        Session(
          id: SessionID(harness: .openCode, value: "ses_a"), root: window.key,
          project: Project(root: "/work/alpha"), workingDirectory: "/work/alpha",
          title: "Fix the login", state: .idle, lastActivityAt: epoch.addingTimeInterval(200),
          resumeCommand: "opencode --session ses_a --standalone --auto",
          markers: [Scene.marker: ["ses_a"]])
      ])
    #expect(reading.engines == [])
    #expect(reading.tools == [])
  }

  @Test func `a window without its own server is connected to the shared one`() throws {
    try home.add("ses_a", title: "Fix the login", busy: 100, idle: 200)
    let window = Scene.window(10, ["-s", "ses_a"])
    // The window that started it is above it, and still it is not that window's own.
    let service = Scene.service(20, below: 10)

    let reading = scene.read([window, service])

    let session = try #require(reading.sessions.first)
    #expect(reading.sessions.count == 1)
    #expect(session.id.value == "ses_a")
    #expect(session.engines == [service.key])
    #expect(session.resumeCommand == "opencode --session ses_a")
    #expect(reading.engines == [Engine(root: service.key, harness: .openCode, comesBack: true)])
  }

  @Test func `a window that was not told which server to use is on none started by hand`() throws {
    try home.add("ses_a", busy: 100, idle: 200)
    let window = Scene.window(10, ["-s", "ses_a"])
    let (service, byHand) = (Scene.service(20), Scene.window(30, ["serve"]))

    #expect(scene.read([window, byHand]).session("ses_a")?.engines == [])
    #expect(scene.read([window, byHand, service]).session("ses_a")?.engines == [service.key])
  }

  @Test func `a server started by hand is an engine that does not come back`() {
    let server = Scene.window(20, ["serve", "--port", "4096"])

    let reading = scene.read([server])

    #expect(reading.sessions == [])
    #expect(reading.engines == [Engine(root: server.key, harness: .openCode, comesBack: false)])
  }

  static let windows: [[String]] = [
    [], ["/work/alpha"], ["--auto", "/work/alpha"], ["mini"], ["run", "Fix the login"],
    ["--print-logs", "run", "stats"], ["--prompt", "serve"], ["-p", "stats", "/work/alpha"],
    ["--log-level", "debug"], ["--log-level=debug", "--continue"], ["--server=localhost:4096"],
    ["./serve"], ["--", "/work/alpha"], ["run", "--", "--version"],
  ]

  @Test(arguments: windows)
  func `a program a person talks to is a window`(words: [String]) {
    #expect(scene.read([Scene.window(10, words)]).sessions.map(\.id.value) == ["pid-10"])
  }

  static let others: [[String]] =
    [
      "service", "mcp", "api", "debug", "auth", "login", "plugin", "models", "stats", "session",
      "reload", "machine", "pair", "acp", "upgrade", "update", "uninstall",
    ].map { [$0] } + [
      ["serve"], ["serve", "--stdio"], ["serve", "--service"], ["--print-logs", "stats"],
      ["--log-level", "debug", "serve", "--stdio"], ["--prompt", "run", "stats"],
      ["session", "list"], ["mcp", "add", "run"],
    ]

  @Test(arguments: others)
  func `any other command is no window`(words: [String]) {
    #expect(scene.read([Scene.window(10, words)]).sessions == [])
  }

  /// The desktop application asks for the version before it uses the program, and so does whoever
  /// connects to the shared server.
  static let questions: [[String]] = [
    ["--version"], ["-v"], ["--help"], ["-h"], ["--wizard"], ["--completions", "zsh"],
    ["--completions=zsh"], ["--log-level", "debug", "--version"], ["-v", "/work/alpha"],
    ["run", "--help"], ["serve", "--help"], ["serve", "--service", "--version"],
    ["serve", "--stdio", "-h"],
  ]

  @Test(arguments: questions)
  func `a question to the program is neither a window nor a server`(words: [String]) {
    #expect(!OpenCodeProcesses(.of(Scene.window(10, words))).isRunning)
  }

  @Test func `what is not OpenCode, or runs no more, is no window`() {
    let processes: [ProcessRecord] = [
      .make(10, path: "/opt/bin/opencode", arguments: ["opencode"], zombie: true),
      .make(
        11, path: "/Applications/OpenCode.app/Contents/MacOS/OpenCode", arguments: ["OpenCode"]),
      .make(12, path: "/opt/lib/opencode-pty", arguments: ["opencode-pty"]),
      .make(13, path: "/bin/zsh", arguments: ["zsh", "opencode"]),
      // The system does not tell what somebody else's program was started with.
      .make(14, path: "/opt/bin/opencode", arguments: []),
    ]

    #expect(scene.read(processes) == HarnessReading())
  }

  // MARK: Which conversation

  @Test func `a window started with nothing is known by what its server runs`() throws {
    try home.add("ses_a", title: "Fix the login", busy: 100, idle: 200)
    try home.add("ses_agent", parent: "ses_a", busy: 110, idle: 150)
    let processes = [
      Scene.window(10), Scene.server(11, of: 10), Scene.tool(12, below: 11, for: "ses_agent"),
    ]

    let session = try #require(scene.read(processes).sessions.first)

    // An agent runs the tool, and the conversation it works for is the Session.
    #expect(session.id.value == "ses_a")
    #expect(session.title == "Fix the login")
    #expect(session.resumeCommand == "opencode --session ses_a")
  }

  @Test func `the conversation a window was started with need not be the one it shows`() throws {
    try home.add("ses_asked", busy: 100, idle: 110)
    try home.add("ses_first", busy: 200, idle: 210)
    try home.add("ses_last", busy: 300, idle: 310)
    try home.add("ses_agent", parent: "ses_last")
    let window = [Scene.window(10, ["--session", "ses_asked"]), Scene.server(11, of: 10)]
    let first = Scene.tool(12, below: 11, for: "ses_first")
    let last = Scene.tool(13, below: 12, for: "ses_agent")

    // The one that was worked in last is the one on the screen, whichever way it is known.
    #expect(scene.read(window).sessions.map(\.id.value) == ["ses_asked"])
    #expect(scene.read(window + [first]).sessions.map(\.id.value) == ["ses_first"])
    #expect(scene.read(window + [last, first]).sessions.map(\.id.value) == ["ses_last"])
    try home.change("UPDATE session_v2 SET time_idle = time_idle + 900000 WHERE id = 'ses_asked'")
    #expect(scene.read(window + [last, first]).sessions.map(\.id.value) == ["ses_asked"])
  }

  @Test func `a conversation that works now is the last one, whenever it began`() throws {
    try home.add("ses_long", busy: 100, claimed: 100)
    try home.add("ses_done", busy: 200, idle: 900)
    let processes = [
      Scene.window(10, ["--session", "ses_done"]), Scene.server(11, of: 10),
      Scene.tool(12, below: 11, for: "ses_long"),
    ]

    #expect(scene.read(processes).sessions.map(\.id.value) == ["ses_long"])
  }

  /// Whoever wrote that was a newer OpenCode than the one that wrote the others.
  @Test func `one whose times nobody can read is later than one with times`() throws {
    try home.add("ses_a", busy: 200, idle: 300)
    try home.add("ses_b", busy: 100, idle: 150)
    try home.hideTimes(of: "ses_b")
    let window = Scene.window(10, ["--session", "ses_a"])

    let processes = [window, Scene.server(11, of: 10), Scene.tool(12, below: 11, for: "ses_b")]
    let session = try #require(scene.read(processes).sessions.first)

    #expect(session.id.value == "ses_b")
    #expect(session.state == .unknown)
  }

  @Test func `an identifier of an agent stands for the conversation at the top`() throws {
    try home.add("ses_a", busy: 100, idle: 200)
    try home.add("ses_agent", parent: "ses_a")

    let session = scene.read([Scene.window(10, ["--session=ses_agent"])]).sessions.first

    #expect(session?.id.value == "ses_a")
    #expect(session?.resumeCommand == "opencode --session ses_a")
  }

  @Test func `a window that goes on in a copy does not show the conversation it was given`() throws
  {
    try home.add("ses_a", busy: 100, idle: 200)

    let reading = scene.read([Scene.window(10, ["mini", "--session", "ses_a", "--fork"])])

    #expect(reading.sessions.map(\.id.value) == ["pid-10"])
  }

  @Test func `a window started from a conversation is not taken for that conversation`() throws {
    try home.add("ses_outer", busy: 800, idle: 900)
    try home.add("ses_inner", busy: 100, idle: 200)
    let outer = [Scene.window(10, ["-s", "ses_outer"]), Scene.server(11, of: 10)]
    // Everything an agent starts inherits its marker, and so does what that starts.
    let inherited = [Scene.marker: "ses_outer"]
    let inner = [
      Scene.window(20, ["run", "Fix the login"], below: 11, markers: inherited),
      Scene.server(21, of: 20), Scene.tool(22, below: 21, for: "ses_outer"),
      Scene.tool(23, below: 21, for: "ses_inner"),
    ]

    let reading = scene.read(outer + inner)

    #expect(reading.sessions.map(\.id.value).sorted() == ["ses_inner", "ses_outer"])
    #expect(reading.session("ses_inner")?.root.pid == 20)
    #expect(reading.session("ses_outer")?.otherWindows == [])
    // Nothing is known of the inner one before it runs something of its own.
    let early = scene.read(outer + inner.prefix(3))
    #expect(early.sessions.map(\.id.value).sorted() == ["pid-20", "ses_outer"])
  }

  @Test func `what a window opened from another one runs says nothing about that one`() throws {
    try home.add("ses_outer", busy: 100, idle: 200)
    try home.add("ses_inner", busy: 800, idle: 900)

    let reading = scene.read([
      Scene.window(10, ["-s", "ses_outer"]), Scene.server(11, of: 10),
      Scene.window(20, ["run", "Fix the login"], below: 11), Scene.server(21, of: 20),
      Scene.tool(22, below: 21, for: "ses_inner"),
    ])

    #expect(reading.session("ses_outer")?.root.pid == 10)
    #expect(reading.session("ses_inner")?.root.pid == 20)
  }

  @Test func `two windows on one conversation are one Session, rooted in the newer one`() throws {
    try home.add("ses_a", busy: 100, idle: 200)
    let older = Scene.window(30, ["--session", "ses_a", "--auto"], at: 10)
    let newer = Scene.window(20, ["--session", "ses_a"], at: 50)
    let other = Scene.window(40, [], at: 70)

    let reading = scene.read([older, newer, other])

    let session = try #require(reading.session("ses_a"))
    #expect(reading.sessions.count == 2)
    #expect(session.root == newer.key)
    #expect(session.otherWindows == [older.key])
    #expect(session.resumeCommand == "opencode --session ses_a")
  }

  @Test func `a window keeps its conversation after its last tool has ended`() throws {
    try home.add("ses_a", title: "Fix the login", busy: 100, idle: 200)
    let window = [Scene.window(10), Scene.server(11, of: 10)]
    let withTool = window + [Scene.tool(12, below: 11, for: "ses_a")]
    var memory = Memory.after(scene.read(withTool), of: withTool, at: 1000)

    #expect(scene.read(window, remembering: memory).sessions.map(\.id.value) == ["ses_a"])

    // The app is started again: what it knew comes from its own file.
    let place = home.url.appendingPathComponent("aam/aam.sqlite")
    try Store(url: place).save(memory, now: epoch.addingTimeInterval(1000))
    memory = try Store(url: place).loadMemory()
    let fresh = Scene.adapter(of: home)
      .read(Scene.snapshot(window, at: 1010), remembering: memory)
    #expect(fresh.sessions.map(\.id.value) == ["ses_a"])
    #expect(fresh.sessions.first?.title == "Fix the login")
  }

  @Test func `what another Harness was remembered for says nothing about a window`() throws {
    try home.add("ses_a", busy: 100, idle: 200)
    let window = Scene.window(10)
    var memory = Memory.empty
    memory.lineage[window.key] = Memory.Lineage(
      session: SessionID(harness: .claudeCode, value: "ses_a"), project: Project(root: "/work"))

    #expect(scene.read([window], remembering: memory).sessions.map(\.id.value) == ["pid-10"])
  }

  @Test func `a window nobody can place says so and offers no way back`() throws {
    // It was given a conversation that is not there yet, or was deleted.
    let window = Scene.window(10, ["--session", "ses_new", "--auto"], in: "/work/beta")

    let session = try #require(scene.read([window]).sessions.first)

    #expect(session.id.value == "pid-10")
    #expect(session.state == .unknown)
    #expect(session.project == Project(root: "/work/beta"))
    #expect(session.title == nil)
    #expect(session.lastActivityAt == nil)
    #expect(session.resumeCommand == nil)
    #expect(session.markers == [:])
  }

  @Test(arguments: [["--session", ""], ["--session="], ["-s"]])
  func `a window given no identifier was not started with a conversation`(words: [String]) throws {
    #expect(scene.read([Scene.window(10, words)]).sessions.map(\.id.value) == ["pid-10"])

    // Without the database, what it was started with is all there is.
    try FileManager.default.removeItem(at: home.folder)
    let session = scene.read([Scene.window(10, words)]).sessions.first
    #expect(session?.id.value == "pid-10")
    #expect(session?.resumeCommand == nil)
  }

  @Test func `an identifier with anything odd in it is no part of a command`() throws {
    try home.add("ses_a; rm -rf ~", busy: 100, idle: 200)

    let session = scene.read([Scene.window(10, ["--session", "ses_a; rm -rf ~"])]).sessions.first

    #expect(session?.id.value == "ses_a; rm -rf ~")
    #expect(session?.resumeCommand == nil)
  }

  /// All three are the same to OpenCode, and it tells nobody about two of them.
  @Test(arguments: [
    ["--yolo"], ["--dangerously-skip-permissions"],
    ["--yolo", "--auto", "--dangerously-skip-permissions"],
  ])
  func `whoever has allowed it everything does so again, by whichever name`(
    words: [String]
  ) throws {
    try home.add("ses_a", busy: 100, idle: 200)

    let session = scene.read([Scene.window(10, ["--session", "ses_a"] + words)]).sessions.first

    #expect(session?.resumeCommand == "opencode --session ses_a --auto")
  }

  // MARK: A server somebody named

  @Test func `a window on a server of this Mac is like any other`() throws {
    try home.add("ses_a", title: "Fix the login", busy: 100, idle: 200)
    let server = Scene.window(20, ["serve", "--port", "4096"])
    for address in ["http://localhost:4096", "127.0.0.1:4096", "http://[::1]:4096/", "localhost"] {
      let window = Scene.window(10, ["--server", address, "--session", "ses_a"])

      let session = try #require(scene.read([window, server]).sessions.first)

      #expect(session.id.value == "ses_a", "\(address)")
      #expect(session.state == .idle, "\(address)")
      #expect(session.engines == [server.key], "\(address)")
      #expect(session.resumeCommand == "opencode --session ses_a", "\(address)")
    }
  }

  @Test(arguments: [
    "https://example.com", "example.com:4096", "http://10.0.0.7:4096", "", "http://",
  ])
  func `what a window does on a server elsewhere cannot be told`(address: String) throws {
    try home.add("ses_a", title: "Fix the login", busy: 100, idle: 200)
    let service = Scene.service(20)
    let words = ["--server=\(address)"]

    let unnamed = scene.read([Scene.window(10, words), service]).sessions.first
    #expect(unnamed?.id.value == "pid-10")
    #expect(unnamed?.state == .unknown)
    #expect(unnamed?.engines == [])
    #expect(unnamed?.mayShow == nil)

    // The one kept here may be a copy, so what it says is not true of the one over there.
    let named = scene.read([Scene.window(10, words + ["-s", "ses_a"]), service]).sessions.first
    #expect(named?.id.value == "ses_a")
    #expect(named?.state == .unknown)
    #expect(named?.engines == [])
    #expect(named?.resumeCommand == nil)
  }

  @Test func `an address of this Mac behind which no server runs leads elsewhere`() throws {
    try home.add("ses_a", busy: 100, idle: 200)
    let words = ["--server", "http://localhost:4096", "--session", "ses_a"]

    let session = try #require(scene.read([Scene.window(10, words)]).session("ses_a"))

    #expect(session.state == .unknown)
    #expect(session.engines == [])
    #expect(session.resumeCommand == nil)
  }
}
