import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Markers of which nobody can tell whose they are. What carries one may belong to a conversation
/// somebody still works in, so it must not pass for something left behind. Every conversation here
/// is made up.
struct OpenCodeUnknownMarkersTests {
  typealias Scene = OpenCodeScene

  static let (first, second) = (
    "00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000002"
  )

  let scene: OpenCodeScene
  var home: OpenCodeHome { scene.home }

  init() throws {
    scene = try OpenCodeScene()
    try home.add("ses_a", busy: 200, idle: 300)
    try home.add("ses_agent", parent: "ses_a", busy: 210, idle: 220)
  }

  func unknown(
    _ processes: ProcessRecord..., at now: Double = 1000, remembering memory: Memory = .empty
  ) -> [String: Set<String>] {
    scene.read(processes, at: now, remembering: memory).unknownMarkers
  }

  /// Memory of a Session with these markers, last seen at this time and over since.
  func memory(
    of harness: HarnessID, _ id: String, markers: [String: Set<String>], seenAt: Double = 500,
    migratedAt: Double? = nil
  ) -> Memory {
    var memory = Memory.empty
    memory.sessions[SessionID(harness: harness, value: id)] = Memory.PastSession(
      project: Project(root: "/work/alpha"), title: nil, markers: markers,
      lastSeenAt: epoch.addingTimeInterval(seenAt), endedAt: epoch.addingTimeInterval(seenAt))
    memory.migratedAt = migratedAt.map(epoch.addingTimeInterval)
    return memory
  }

  /// A server of OpenCode that has nothing to do with any of this.
  let elsewhere = [
    OpenCodeScene.window(30, [], in: "/work/beta"), OpenCodeScene.server(31, of: 30),
  ]
  /// Something that hangs below nothing any more.
  let tool = OpenCodeScene.tool(50, for: "ses_agent", claude: first)

  // MARK: A database that cannot be read

  @Test func `without the database nobody can tell whose any marker of OpenCode is`() throws {
    try FileManager.default.removeItem(at: home.folder)
    #expect(unknown(tool) == [Scene.marker: ["ses_agent"]])
    // Only where a server runs can Claude Code belong to a conversation.
    #expect(
      unknown(tool, elsewhere[0], elsewhere[1])
        == [Scene.marker: ["ses_agent"], Scene.claudeMarker: [Self.first]])

    // What a Session of Claude Code is remembered for is known. What one of OpenCode is
    // remembered for is not, because the conversation may go on somewhere.
    let known = memory(of: .claudeCode, Self.first, markers: [Scene.claudeMarker: [Self.first]])
    #expect(
      unknown(tool, elsewhere[0], elsewhere[1], remembering: known)
        == [Scene.marker: ["ses_agent"]])
    let claimed = memory(of: .openCode, "ses_a", markers: [Scene.claudeMarker: [Self.first]])
    #expect(
      unknown(tool, elsewhere[0], elsewhere[1], remembering: claimed)
        == [Scene.marker: ["ses_agent"], Scene.claudeMarker: [Self.first]])
  }

  @Test func `without the database what only memory ties to a conversation is in doubt too`() throws
  {
    try FileManager.default.removeItem(at: home.folder)
    let hidden = ProcessRecord.make(51, path: "/bin/zsh", terminal: false)
    var memory = Memory.empty
    memory.lineage[hidden.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "ses_a"), project: Project(root: "/work/alpha"))

    #expect(unknown(hidden, remembering: memory) == [Scene.marker: ["ses_a"]])
  }

  // MARK: Conversations nobody shows

  @Test func `without an engine a conversation is over when no window can show it`() throws {
    try home.add("ses_last", busy: 400, idle: 500)
    #expect(unknown(tool) == [:])
    // A window in another folder does not count, nor one opened after everything was over, which
    // begins with the last conversation at most.
    #expect(unknown(tool, elsewhere[0]) == [:])
    #expect(unknown(tool, Scene.window(10, [], at: 501)) == [:])
    // Nor does one that shows what is on another Mac.
    #expect(unknown(tool, Scene.window(10, ["--server=https://example.com"], at: 100)) == [:])
  }

  @Test func `one that a window may show is in doubt, with its agents`() throws {
    try home.setClaudeSession(Self.first, of: "ses_agent")
    let top = Scene.tool(51, for: "ses_a")
    // The window was opened before the conversation was last worked in, or after that. Then it may
    // show the last one of its folder.
    for window in [
      Scene.window(10, [], at: 100), Scene.window(10, [], in: nil, at: 100),
      Scene.window(10, [], at: 301), Scene.window(10, [], in: nil, at: 301),
    ] {
      #expect(
        unknown(tool, top, window)
          == [Scene.marker: ["ses_a", "ses_agent"], Scene.claudeMarker: [Self.first]])
    }
  }

  @Test func `one with times nobody can read is in doubt, whatever runs`() throws {
    try home.add("ses_b", busy: 200, idle: 300)
    try home.setClaudeSession(Self.first, of: "ses_agent")
    let other = Scene.tool(51, for: "ses_b")
    #expect(unknown(tool, other) == [:])

    for hidden in ["ses_a", "ses_agent"] {
      try home.hideTimes(of: hidden)
      for processes in [[], [elsewhere[0]], elsewhere] {
        let reading = scene.read([tool, other] + processes)
        #expect(
          reading.unknownMarkers
            == [Scene.marker: ["ses_agent"], Scene.claudeMarker: [Self.first]])
      }
    }
  }

  @Test func `one that may go on in the server of a window is in doubt, whatever that shows`()
    throws
  {
    // Both work, so nothing says that the window has gone back to `ses_c`.
    for id in ["ses_b", "ses_c"] { try home.add(id, busy: 400, written: 900, claimed: 400) }
    let left = Scene.tool(51, for: "ses_c")
    let window = Scene.window(10, ["--session", "ses_b"])

    #expect(unknown(left, window, Scene.server(11, of: 10)) == [Scene.marker: ["ses_c"]])
    // No server that was there when its run began is left.
    #expect(unknown(left, window, Scene.server(11, of: 10, at: 500)) == [:])
    #expect(unknown(left, elsewhere[0], elsewhere[1]) == [:])
  }

  @Test func `where an engine runs, one is a Session or it is over`() throws {
    try home.setClaudeSession(Self.first, of: "ses_agent")
    let lost = Scene.window(10, [], in: "/work/beta", at: 100)
    for engine in [Scene.service(20), Scene.window(20, ["serve"])] {
      let soon = scene.read([tool, engine, lost], at: 1000)
      #expect(soon.sessions.map(\.id.value) == ["pid-10", "ses_a"])
      #expect(soon.unknownMarkers == [:])
      let later = scene.read([tool, engine, lost], at: 300 + 7200)
      #expect(later.sessions.map(\.id.value) == ["pid-10"])
      #expect(later.unknownMarkers == [:])
    }
  }

  @Test func `what memory ties to a conversation is in doubt as long as that is`() {
    // It was opened before the conversation was last worked in.
    let lost = Scene.window(10, [], at: 100)
    let hidden = ProcessRecord.make(51, path: "/bin/zsh", terminal: false)
    var seen = memory(of: .openCode, "ses_a", markers: [:])
    seen.lineage[hidden.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "ses_a"), project: Project(root: "/work/alpha"))
    #expect(unknown(hidden, remembering: seen) == [:])
    #expect(unknown(hidden, lost, remembering: seen) == [Scene.marker: ["ses_a"]])
    #expect(unknown(hidden, Scene.service(20), remembering: seen) == [:])

    // It once went on in this session of Claude Code, and only memory knows.
    let old = Scene.tool(52, claude: Self.second)
    let claimed = memory(of: .openCode, "ses_a", markers: [Scene.claudeMarker: [Self.second]])
    #expect(unknown(old, lost, remembering: claimed) == [Scene.claudeMarker: [Self.second]])
    #expect(unknown(old, elsewhere[0], elsewhere[1], remembering: claimed) == [:])
    #expect(unknown(old, Scene.service(20), remembering: claimed) == [:])
    // While a window shows the conversation there is no doubt.
    #expect(
      unknown(old, Scene.service(20), Scene.window(10, ["-s", "ses_a"]), remembering: claimed)
        == [:])
  }

  @Test func `what a window left that nobody could place is in no doubt`() {
    let hidden = ProcessRecord.make(51, path: "/bin/zsh", terminal: false)
    var memory = memory(of: .openCode, "pid-10", markers: [:])
    memory.lineage[hidden.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "pid-10"),
      project: Project(root: "/work/alpha"))

    #expect(unknown(hidden, elsewhere[0], elsewhere[1], remembering: memory) == [:])
  }

  @Test func `a conversation the database does not have is in doubt while a server runs`() {
    let tool = Scene.tool(50, for: "ses_x")
    #expect(unknown(tool) == [:])
    #expect(unknown(tool, Scene.service(20)) == [Scene.marker: ["ses_x"]])
    // A window is connected to one, wherever that is.
    #expect(unknown(tool, elsewhere[0]) == [Scene.marker: ["ses_x"]])

    // It was deleted, and its Session is remembered.
    let known = memory(of: .openCode, "ses_y", markers: [Scene.marker: ["ses_x", "ses_y"]])
    #expect(unknown(tool, Scene.service(20), remembering: known) == [:])
  }

  // MARK: Claude Code

  @Test func `a session of Claude Code nobody knows is in doubt while a server runs`() {
    let tool = Scene.tool(50, claude: Self.first)

    #expect(unknown(tool) == [:])
    #expect(unknown(tool, elsewhere[0]) == [:])
    #expect(unknown(tool, elsewhere[0], elsewhere[1]) == [Scene.claudeMarker: [Self.first]])
    #expect(unknown(tool, Scene.service(20)) == [Scene.claudeMarker: [Self.first]])

    let known = memory(of: .claudeCode, Self.first, markers: [Scene.claudeMarker: [Self.first]])
    #expect(unknown(tool, Scene.service(20), remembering: known) == [:])
  }

  @Test func `one that only version 0-1-1 saw may have been a tool of OpenCode`() {
    let tool = Scene.tool(50, claude: Self.first)
    let hidden = ProcessRecord.make(51, path: "/bin/zsh", terminal: false)
    func remembered(seenAt: Double) -> Memory {
      var memory = memory(
        of: .claudeCode, Self.first, markers: [Scene.claudeMarker: [Self.first]], seenAt: seenAt,
        migratedAt: 600)
      memory.lineage[hidden.key] = Memory.Lineage(
        session: SessionID(harness: .claudeCode, value: Self.first),
        project: Project(root: "/work/alpha"))
      return memory
    }
    let before = remembered(seenAt: 599)

    // Whether it still carries the marker for everybody to see or not.
    for process in [tool, hidden] {
      #expect(
        unknown(process, Scene.service(20), remembering: before)
          == [Scene.claudeMarker: [Self.first]])
      #expect(unknown(process, remembering: before) == [:])
      #expect(unknown(process, Scene.service(20), remembering: remembered(seenAt: 601)) == [:])
    }
  }

  /// Later by a minute, or after somebody has set the clock back.
  @Test(arguments: [1060, 900.0])
  func `the whole list of sessions is gone through once a minute at most`(later: Double) throws {
    let window = [Scene.window(10, ["--session", "ses_a"]), Scene.server(11, of: 10)]
    func isClaimed(_ session: String, at now: Double) -> Bool {
      let reading = scene.read(window + [Scene.tool(50, claude: session)], at: now)
      let claimed = reading.session("ses_a")?.markers[Scene.claudeMarker] == [session]
      #expect(reading.unknownMarkers == (claimed ? [:] : [Scene.claudeMarker: [session]]))
      return claimed
    }

    // As long as nothing carries one that is not known, nobody looks for it.
    _ = scene.read(window, at: 990)
    #expect(!isClaimed(Self.first, at: 1000))
    // An agent goes on in it from now on. The conversation itself would be asked every time.
    try home.setClaudeSession(Self.first, of: "ses_agent")
    #expect(!isClaimed(Self.first, at: 1059))
    #expect(isClaimed(Self.first, at: later))
    // What was found once is known for as long as something carries it.
    try home.setClaudeSession(Self.second, of: "ses_agent")
    #expect(isClaimed(Self.first, at: later + 200))
  }

  @Test func `one that comes up after a quiet time is looked for at once`() throws {
    let window = [Scene.window(10, ["--session", "ses_a"]), Scene.server(11, of: 10)]
    try home.setClaudeSession(Self.first, of: "ses_agent")
    _ = scene.read(window, at: 1000)

    let reading = scene.read(window + [Scene.tool(50, claude: Self.first)], at: 1010)

    #expect(reading.session("ses_a")?.markers[Scene.claudeMarker] == [Self.first])
  }

  // MARK: What only memory knows

  /// Memory of Sessions that are over. Each claimed these conversations and one they went on in.
  func memory(of claims: (id: String, conversations: Set<String>)...) -> Memory {
    claims.reduce(into: Memory.empty) { memory, claim in
      let markers = [Scene.marker: claim.conversations, Scene.claudeMarker: [Self.first]]
      memory.sessions[SessionID(harness: .openCode, value: claim.id)] =
        self.memory(of: .openCode, claim.id, markers: markers).sessions.values.first
    }
  }

  @Test func `what a conversation has forgotten is still its own`() throws {
    // It went on in the first one, and goes on in the second one now.
    try home.add("ses_b", busy: 400, idle: 500)
    try home.setClaudeSession(Self.second, of: "ses_b")
    let left = Scene.tool(50, claude: Self.first)
    let memory = memory(of: ("ses_b", ["ses_b"]))
    func claims(_ session: String, _ processes: ProcessRecord...) -> Set<String>? {
      let reading = scene.read(processes, remembering: memory)
      #expect(reading.unknownMarkers == [:])
      return reading.session(session)?.markers[Scene.claudeMarker]
    }

    // Without a window, in one that may show it, and in one that shows it.
    #expect(claims("ses_b", left, Scene.service(20)) == [Self.first, Self.second])
    #expect(claims("ses_a", left, Scene.window(10, ["-s", "ses_a"])) == [Self.first, Self.second])
    #expect(claims("ses_b", left, Scene.window(10, ["-s", "ses_b"])) == [Self.first, Self.second])
  }

  @Test func `a window that still runs it for another conversation does not claim it`() throws {
    // `ses_b` went on in the first one, and somebody has opened it in another window since.
    try home.add("ses_b", busy: 100, idle: 150)
    try home.setClaudeSession(Self.second, of: "ses_b")
    let processes = [
      Scene.window(10, ["-s", "ses_a"]), Scene.server(11, of: 10),
      Scene.claude(12, "--resume", Self.first, below: 11), Scene.window(30, ["-s", "ses_b"]),
    ]

    // Whether something else carries it or not.
    for left in [[], [Scene.tool(50, claude: Self.first)]] {
      let reading = scene.read(processes + left, remembering: memory(of: ("ses_b", ["ses_b"])))
      #expect(reading.session("ses_a")?.markers == [Scene.marker: ["ses_a"]])
      #expect(
        reading.session("ses_b")?.markers == [
          Scene.marker: ["ses_b"], Scene.claudeMarker: [Self.first, Self.second],
        ])
    }
  }

  @Test func `what the database says now counts more than memory`() throws {
    // The window on `ses_a` had it before the database could tell that it is of `ses_b`.
    try home.add("ses_b", busy: 400, idle: 500)
    try home.setClaudeSession(Self.first, of: "ses_b")

    let reading = scene.read(
      [Scene.tool(50, claude: Self.first), Scene.service(20)],
      remembering: memory(of: ("ses_a", ["ses_a"])))

    #expect(reading.sessions.map(\.id.value) == ["ses_b"])
  }

  @Test func `what one of two conversations has forgotten is in doubt while either lives`() throws {
    try home.add("ses_b", busy: 400, idle: 500)
    let left = Scene.tool(50, claude: Self.first)
    let hours = 7200.0
    func isInDoubt(_ memory: Memory, at now: Double) -> Bool {
      let reading = scene.read([left, Scene.service(20)], at: now, remembering: memory)
      return reading.unknownMarkers == [Scene.claudeMarker: [Self.first]]
    }

    // A window showed `ses_a` and may have shown `ses_b`, or each of them claimed it.
    for memory in [
      memory(of: ("ses_a", ["ses_a", "ses_b"])),
      memory(of: ("ses_a", ["ses_a"]), ("ses_b", ["ses_b"])),
    ] {
      #expect(isInDoubt(memory, at: 1000))
      // The one was over at 300, the other one at 500.
      #expect(isInDoubt(memory, at: 499 + hours))
      #expect(!isInDoubt(memory, at: 500 + hours))
    }

    // Both claimed it, and only `ses_b` can have been meant each time.
    let known = memory(of: ("ses_a", ["ses_a", "ses_b"]), ("ses_b", ["ses_b"]))
    let reading = scene.read([left, Scene.service(20)], remembering: known)
    #expect(reading.sessions.map(\.id.value) == ["ses_b"])
    #expect(reading.session("ses_b")?.markers[Scene.claudeMarker] == [Self.first])
    #expect(reading.unknownMarkers == [:])
  }
}
