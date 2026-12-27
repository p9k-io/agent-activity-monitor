import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Whose the processes are that carry a marker of OpenCode, or of Claude Code when OpenCode runs
/// it. Every conversation here is made up.
struct OpenCodeMarkersTests {
  typealias Scene = OpenCodeScene

  static let (first, second, third, fourth) = (
    "00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000002",
    "00000000-0000-4000-8000-000000000003", "00000000-0000-4000-8000-000000000004"
  )

  let scene: OpenCodeScene
  var home: OpenCodeHome { scene.home }
  let window = OpenCodeScene.window(10, ["--session", "ses_a"], at: 100)
  let server = OpenCodeScene.server(11, of: 10, at: 100)

  init() throws {
    scene = try OpenCodeScene()
    try home.add("ses_a", busy: 200, idle: 300)
    try home.add("ses_agent", parent: "ses_a", busy: 210, idle: 220)
    try home.add("ses_quiet", parent: "ses_a", busy: 230, idle: 240)
  }

  /// Claude Code as a server of OpenCode runs it. It has no marker of its own.
  func claude(_ pid: Int32, _ words: String..., below parent: Int32 = 11) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/claude", arguments: ["claude"] + words, terminal: false)
  }

  // MARK: What a Session claims

  @Test func `a Session claims its conversation and the agents something still runs for`() throws {
    let reading = scene.read([window, server, Scene.tool(12, for: "ses_agent")])

    #expect(reading.session("ses_a")?.markers == [Scene.marker: ["ses_a", "ses_agent"]])
    #expect(reading.unknownMarkers == [:])
  }

  @Test func `it claims what goes on for it in Claude Code, wherever that is written`() throws {
    // The conversation itself, an agent of it, and one the database does not know yet.
    try home.setClaudeSession(Self.first, of: "ses_a")
    try home.setClaudeSession(Self.second, of: "ses_quiet")
    let processes = [
      window, server, Scene.tool(20, claude: Self.second),
      claude(12, "-p", "--session-id", Self.third), Scene.tool(21, claude: Self.third),
    ]
    // Another agent went on in one that nothing runs for.
    try home.setClaudeSession(Self.fourth, of: "ses_agent")

    let reading = scene.read(processes)

    #expect(
      reading.session("ses_a")?.markers == [
        Scene.marker: ["ses_a"], Scene.claudeMarker: [Self.first, Self.second, Self.third],
      ])
    #expect(reading.unknownMarkers == [:])
  }

  @Test func `a window started with nothing is known by the Claude Code it runs`() throws {
    try home.setClaudeSession(Self.first, of: "ses_agent")
    let window = Scene.window(10, [], at: 100)

    for tool in [
      claude(12, "--resume", Self.first), claude(12, "--session-id=\(Self.first)"),
      Scene.tool(12, below: 11, claude: Self.first),
    ] {
      let reading = scene.read([window, server, tool])
      #expect(reading.sessions.map(\.id.value) == ["ses_a"])
      #expect(reading.sessions.first?.markers[Scene.claudeMarker] == [Self.first])
    }
    // Whoever started the window left that in its environment.
    let started = Scene.window(10, [], at: 100, markers: [Scene.claudeMarker: Self.first])
    let inherited = Scene.tool(12, below: 11, claude: Self.first)
    #expect(scene.read([started, server, inherited]).sessions.map(\.id.value) == ["pid-10"])
  }

  @Test func `it claims what else it may show, and a window nobody can place claims nothing`()
    throws
  {
    try home.add("ses_left", busy: 150, idle: 160)
    try home.add("ses_next", busy: 400, idle: 500)
    try home.setClaudeSession(Self.first, of: "ses_next")
    let left = Scene.tool(12, below: 11, for: "ses_left")

    let known = scene.read([window, server, left])
    #expect(known.sessions.first?.mayShow?.id.value == "ses_next")
    #expect(
      known.sessions.first?.markers == [
        Scene.marker: ["ses_a", "ses_left", "ses_next"], Scene.claudeMarker: [Self.first],
      ])

    let unknown = scene.read([Scene.window(10, [], at: 100)])
    #expect(unknown.sessions.first?.mayShow?.id.value == "ses_next")
    #expect(unknown.sessions.first?.markers == [:])
  }

  @Test func `no conversation is claimed twice, and the newest window comes first`() throws {
    try home.add("ses_b", busy: 150, idle: 250)
    try home.add("ses_next", busy: 400, idle: 500)
    try home.setClaudeSession(Self.first, of: "ses_b")
    let other = [Scene.window(30, ["--session", "ses_b"], at: 120), Scene.server(31, of: 30)]
    // The first window left something running for the conversation the other one shows.
    let left = [Scene.tool(12, below: 11, for: "ses_b"), claude(13, "--resume", Self.first)]

    let reading = scene.read([window, server] + left + other)

    #expect(reading.sessions.map(\.mayShow?.id.value) == ["ses_next", "ses_next"])
    #expect(reading.session("ses_a")?.markers == [Scene.marker: ["ses_a"]])
    #expect(
      reading.session("ses_b")?.markers == [
        Scene.marker: ["ses_b", "ses_next"], Scene.claudeMarker: [Self.first],
      ])
  }

  // MARK: Whose a process is

  /// Somebody looks, with everything a look takes, and remembers what was found.
  @discardableResult
  func look(
    _ memory: inout Memory, at now: Double, _ processes: ProcessRecord...
  ) -> Inventory {
    struct Fixed: ProcessSource {
      let taken: Snapshot
      func snapshot() -> Snapshot { taken }
    }
    let source = Fixed(taken: Scene.snapshot(processes, at: now))
    let reading = Observer(
      source: source, adapters: [scene.adapter], projects: DirectoryIsProject()
    ).observe(remembering: memory)
    memory.absorb(reading)
    return reading.inventory
  }

  @Test func `what an agent left running is its Session's, and left behind once that is over`()
    throws
  {
    let detached = Scene.tool(50, for: "ses_agent")
    var memory = Memory.empty

    let owner = try #require(
      look(&memory, at: 1000, window, server, detached).session(owning: 50))
    #expect(owner.id.value == "ses_a")
    #expect(owner.processes.last?.evidence == .tagged)

    let left = try #require(look(&memory, at: 1010, detached).projects.first?.loose.first)
    #expect(left.isOrphan)
    #expect(left.formerSession?.value == "ses_a")
  }

  @Test func `a database that cannot be read leaves nothing behind`() throws {
    let marked = Scene.tool(50, for: "ses_agent")
    // The system hides what its own programs have in their environment.
    let hidden = ProcessRecord.make(51, path: "/bin/zsh", terminal: false)
    var memory = Memory.empty
    look(
      &memory, at: 1000, window, server, marked,
      ProcessRecord.make(
        51, parent: 11, path: "/bin/zsh", terminal: false))
    #expect(memory.lineage[hidden.key]?.session.value == "ses_a")
    try home.change("ALTER TABLE session_v2 RENAME COLUMN time_busy TO busy")

    for (now, processes) in [(1010.0, [marked, hidden]), (1020, [window, marked, hidden])] {
      let inventory =
        processes.count == 2
        ? look(&memory, at: now, processes[0], processes[1])
        : look(&memory, at: now, processes[0], processes[1], processes[2])
      #expect(inventory.projects.flatMap(\.loose).allSatisfy { !$0.isOrphan }, "\(now)")
      #expect(inventory.unattributed.isEmpty)
    }

    // Once it can be read again, everything is as before.
    try home.change("ALTER TABLE session_v2 RENAME COLUMN busy TO time_busy")
    let left = look(&memory, at: 1030, marked, hidden).projects.flatMap(\.loose)
    #expect(left.map(\.isOrphan) == [true, true])
  }

  @Test func `a conversation forgets what it went on in, and its Session does not`() throws {
    try home.setClaudeSession(Self.first, of: "ses_a")
    let detached = Scene.tool(50, claude: Self.first)
    var memory = Memory.empty
    look(&memory, at: 1000, window, server)
    try home.setClaudeSession(Self.second, of: "ses_a")

    let owner = look(&memory, at: 1010, window, server, detached).session(owning: 50)

    #expect(owner?.id.value == "ses_a")
    #expect(memory.sessions[try #require(owner?.id)]?.markers[Scene.claudeMarker]?.count == 2)
  }
}
