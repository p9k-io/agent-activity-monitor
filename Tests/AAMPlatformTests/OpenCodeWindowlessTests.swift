import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// A conversation goes on in the shared server without a window: one that was started from a phone,
/// or in a window that was closed since. It is a Session for as long as there is anything to see of
/// it. Every conversation here is made up.
struct OpenCodeWindowlessTests {
  typealias Scene = OpenCodeScene

  static let hour = 3600.0
  /// When somebody looks.
  static let now = 10 * hour
  static let service = Scene.service(20)

  /// One conversation and all there is to see of it.
  struct Case: CustomTestStringConvertible, Sendable {
    let testDescription: String
    /// Adds the conversation `ses_a` to the database.
    let write: @Sendable (OpenCodeHome) throws -> Void
    /// What runs beside the shared server.
    var processes: [ProcessRecord] = []
    /// When the Mac woke up last.
    var woke: Double?
    /// What the Session is doing. Nil when there is none.
    let state: SessionState?
  }

  /// The conversation was over this long ago.
  static func over(_ hours: Double) -> @Sendable (OpenCodeHome) throws -> Void {
    { try $0.add("ses_a", busy: now - hours * hour - 60, idle: now - hours * hour) }
  }

  /// It has a run that is not over. Something was written this long ago.
  static func running(
    written hours: Double, since began: Double = 7200
  ) -> @Sendable (OpenCodeHome) throws -> Void {
    { try $0.add("ses_a", busy: began, written: now - hours * hour, claimed: began) }
  }

  static let served = Scene.tool(30, below: 20, for: "ses_a")
  static let detached = Scene.tool(50, for: "ses_a")

  static let cases = [
    Case(testDescription: "it works", write: running(written: 0.1), state: .working),
    Case(
      testDescription: "it has waited for an answer for hours",
      write: {
        try running(written: 5)($0)
        try $0.addMessage(of: "ses_a", tools: [("question", "running")])
      }, state: .waiting),
    Case(
      testDescription: "only its agent works",
      write: {
        try over(5)($0)
        try $0.add(
          "ses_agent", parent: "ses_a", busy: now - 5 * hour, written: now - 60,
          claimed: now - 5 * hour)
      }, state: .background),
    Case(
      testDescription: "the server runs something for it", write: over(9), processes: [served],
      state: .idle),
    Case(
      testDescription: "it has been silent for long, and the server runs something for it",
      write: running(written: 5), processes: [served], state: .working),
    Case(
      testDescription: "it has been silent for long, and nothing runs", write: running(written: 5),
      state: nil),
    Case(
      testDescription: "it left something running a moment ago", write: over(1.99),
      processes: [detached], state: .idle),
    Case(
      testDescription: "it left something running two hours ago", write: over(2),
      processes: [detached], state: nil),
    Case(
      testDescription: "it is silent, and what it left running is no sign of life",
      write: running(written: 5), processes: [detached], state: nil),
    Case(
      testDescription: "the Mac has slept since", write: over(5), processes: [detached],
      woke: now - 1.9 * hour, state: .idle),
    Case(
      testDescription: "the Mac woke up long ago as well", write: over(5), processes: [detached],
      woke: now - 2 * hour, state: nil),
    Case(
      testDescription: "nobody can read when somebody worked in it",
      write: {
        try over(5)($0)
        try $0.hideTimes(of: "ses_a")
      }, processes: [detached], state: .unknown),
    Case(
      testDescription: "nobody can read that, and there is nothing else to see",
      write: {
        try over(5)($0)
        try $0.hideTimes(of: "ses_a")
      }, state: nil),
    Case(testDescription: "it is over and has nothing", write: over(0.1), state: nil),
    Case(
      testDescription: "it has an application open", write: over(0.1),
      processes: [
        .make(
          50, path: "/Applications/Containers.app/Contents/MacOS/Containers", terminal: false,
          markers: [Scene.marker: "ses_a"])
      ], state: nil),
    Case(
      testDescription: "it has a tool running that only lies in an application", write: over(0.1),
      processes: [
        .make(
          50, path: "/Applications/Containers.app/Contents/Resources/bin/kubectl",
          terminal: false, markers: [Scene.marker: "ses_a"])
      ], state: .idle),
    // A window from which nobody can tell what it shows may show it.
    Case(
      testDescription: "a window in its folder may show it", write: over(5),
      processes: [detached, Scene.window(10, [], at: now - 6 * hour)], state: .idle),
    Case(
      testDescription: "a window whose folder is hidden may show it", write: over(5),
      processes: [detached, Scene.window(10, [], in: nil, at: now - 6 * hour)], state: .idle),
    Case(
      testDescription: "a window in another folder cannot", write: over(5),
      processes: [detached, Scene.window(10, [], in: "/work/beta", at: now - 6 * hour)],
      state: nil),
    Case(
      testDescription: "a window that was opened later may show it as the last of its folder",
      write: over(5), processes: [detached, Scene.window(10, [], at: now - 4 * hour)], state: .idle),
    Case(
      testDescription: "a window whose folder is hidden may show the last one of any",
      write: over(5), processes: [detached, Scene.window(10, [], in: nil, at: now - 4 * hour)],
      state: .idle),
    Case(
      testDescription: "a window that was opened later cannot once another one is the last",
      write: {
        try over(5)($0)
        try $0.add("ses_last", busy: now - 5 * hour, idle: now - 4.5 * hour)
      }, processes: [detached, Scene.window(10, [], at: now - 4 * hour)], state: nil),
    Case(
      testDescription: "a window on another Mac cannot", write: over(5),
      processes: [
        detached, Scene.window(10, ["--server=https://example.com"], at: now - 6 * hour),
      ], state: nil),
  ]

  @Test(arguments: cases)
  func `a conversation without a window is a Session while there is something to see of it`(
    of case: Case
  ) throws {
    let scene = try OpenCodeScene(woke: `case`.woke)
    try `case`.write(scene.home)

    let reading = scene.read([Self.service] + `case`.processes, at: Self.now)

    let session = reading.session("ses_a")
    #expect(session?.state == `case`.state)
    if let session {
      #expect(!session.ownsRoot)
      #expect(session.root == Self.service.key)
      #expect(session.engines == [Self.service.key])
    }
    // Whether it is one or over, that much is known.
    #expect(reading.unknownMarkers == [:])
  }

  @Test(arguments: cases)
  func `without a server there is none, whatever there is to see`(of case: Case) throws {
    let scene = try OpenCodeScene(woke: `case`.woke)
    try `case`.write(scene.home)

    #expect(scene.read(`case`.processes, at: Self.now).session("ses_a") == nil)
  }

  @Test(arguments: cases.filter { $0.state == nil })
  func `once it is none, what it left running is left behind`(case: Case) throws {
    let scene = try OpenCodeScene(woke: `case`.woke)
    try `case`.write(scene.home)
    var memory = Memory.empty

    let reading = scene.look(
      [Self.service] + `case`.processes, at: Self.now, remembering: &memory)

    #expect(reading.inventory.projects.flatMap(\.loose).allSatisfy { $0.isOrphan })
  }

  // MARK: What there is to tell

  @Test func `a Session without a window has everything else`() throws {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", in: "/work/beta", title: "Fix the login", busy: 100, idle: 200)
    try scene.home.add("ses_agent", parent: "ses_a", in: "/work/beta", busy: 110, idle: 120)

    let reading = scene.read([Self.service, Scene.tool(30, below: 20, for: "ses_agent")])

    let session = try #require(reading.sessions.first)
    #expect(reading.sessions.count == 1)
    #expect(session.id == SessionID(harness: .openCode, value: "ses_a"))
    #expect(session.title == "Fix the login")
    #expect(session.project == Project(root: "/work/beta"))
    #expect(session.workingDirectory == "/work/beta")
    #expect(session.lastActivityAt == epoch.addingTimeInterval(200))
    #expect(session.resumeCommand == "opencode --session ses_a")
    #expect(session.markers == [Scene.marker: ["ses_a", "ses_agent"]])
    #expect(session.branches.map(\.pid) == [30])
    #expect(session.otherWindows == [])
    #expect(session.mayShow == nil)
    #expect(session.isOpenInApp == false)
  }

  @Test func `a program of the system it left is known by what is remembered`() throws {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", busy: 500, idle: 600)
    let hidden = Scene.shell(50)
    var memory = Memory.empty
    #expect(scene.look([Self.service, hidden], remembering: &memory).sessions == [])
    memory.lineage[hidden.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "ses_a"), project: Project(root: "/work/alpha"))

    let reading = scene.look([Self.service, hidden], remembering: &memory)

    #expect(reading.inventory.session(owning: 50)?.id.value == "ses_a")
    #expect(reading.inventory.session(owning: 50)?.processes.map(\.evidence) == [.remembered])
  }

  @Test func `what a process carries tells more than what is remembered of it`() throws {
    // It was started for `ses_b` in a window that is remembered for `ses_a`.
    let scene = try OpenCodeScene()
    for id in ["ses_a", "ses_b"] { try scene.home.add(id, busy: 500, idle: 600) }
    let tool = Scene.tool(50, for: "ses_b")
    var memory = Memory.empty
    memory.lineage[tool.key] = Memory.Lineage(
      session: SessionID(harness: .openCode, value: "ses_a"), project: Project(root: "/work/alpha"))

    let reading = scene.look([Self.service, tool], remembering: &memory)

    #expect(reading.sessions.map(\.id.value) == ["ses_b"])
    #expect(reading.inventory.session(owning: 50)?.id.value == "ses_b")
  }

  @Test func `whoever started the server has nothing to do with what others left`() throws {
    // An agent of `ses_a` started it, so everything it runs has that marker. What goes on in
    // Claude Code has another one besides.
    let scene = try OpenCodeScene()
    let uuid = "00000000-0000-4000-8000-000000000001"
    for id in ["ses_a", "ses_b"] { try scene.home.add(id, busy: 500, idle: 600) }
    try scene.home.setClaudeSession(uuid, of: "ses_b")
    let service = Scene.window(20, ["serve", "--service"], markers: [Scene.marker: "ses_a"])
    let left = Scene.tool(50, for: "ses_a", claude: uuid)
    var memory = Memory.empty

    let reading = scene.look([service, left], remembering: &memory)

    #expect(reading.sessions.map(\.id.value) == ["ses_b"])
    #expect(reading.inventory.session(owning: 50)?.id.value == "ses_b")

    // Where there is nothing else to go by, it may as well be of that one.
    let both = scene.look([service, left, Scene.tool(51, for: "ses_a")], remembering: &memory)
    #expect(both.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    #expect(both.inventory.session(owning: 50)?.processes.map(\.process.pid) == [50])
    #expect(both.inventory.session(owning: 51)?.processes.map(\.process.pid) == [51])
  }

  // MARK: Several engines

  /// A server somebody started by hand.
  static func byHand(_ pid: Int32, at start: Double) -> ProcessRecord {
    Scene.window(pid, ["serve"], in: "/home/someone", at: start)
  }

  @Test func `a conversation counts to every server that was there for its last run`() throws {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", busy: 500, idle: 600)
    func engines(_ servers: ProcessRecord...) -> [Int32]? {
      let session = scene.read(servers + [Self.detached]).session("ses_a")
      #expect(session?.root == session?.engines.first)
      return session?.engines.map(\.pid)
    }

    // The shared one comes first, however new the others are.
    #expect(
      engines(Self.byHand(21, at: 300), Self.service, Self.byHand(22, at: 400)) == [20, 22, 21])
    // One that was started later has not led the run.
    #expect(engines(Self.service, Self.byHand(21, at: 501)) == [20])
    #expect(engines(Scene.service(20, at: 501), Self.byHand(21, at: 300)) == [21])
    #expect(engines(Self.byHand(21, at: 300), Self.byHand(22, at: 400)) == [22, 21])
    // Somebody has to be named, also when none of them was there.
    #expect(engines(Self.byHand(21, at: 700), Scene.service(20, at: 501)) == [20])
    #expect(engines(Scene.service(20, at: 501)) == [20])
  }

  @Test func `the last run counts, also when it is that of an agent or not over`() throws {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", busy: 100, idle: 200)
    try scene.home.add("ses_agent", parent: "ses_a", busy: 500, idle: 600)
    try scene.home.add("ses_b", busy: 100, idle: 200, written: 900, claimed: 500)
    let servers = [Self.service, Self.byHand(21, at: 300)]

    let reading = scene.read(servers + [Self.detached])

    #expect(reading.session("ses_a")?.engines.map(\.pid) == [20, 21])
    #expect(reading.session("ses_b")?.engines.map(\.pid) == [20, 21])
  }

  @Test func `what a server runs for a conversation tells where it goes on`() throws {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", busy: 500, idle: 600)

    let session = scene.read([
      Self.service, Self.byHand(21, at: 0), Scene.tool(30, below: 21, for: "ses_a"),
    ]).session("ses_a")

    #expect(session?.root.pid == 21)
    #expect(session?.engines.map(\.pid) == [21])
  }

  // MARK: Whose a conversation is

  /// The conversation the window shows, and one somebody worked in later in the same folder.
  func shown(_ write: (OpenCodeHome) throws -> Void) throws -> OpenCodeScene {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_w", busy: 100, idle: 200)
    try write(scene.home)
    return scene
  }
  let window = Scene.window(10, ["--session", "ses_w"])

  @Test func `one that works is a Session of its own, even if a window may show it`() throws {
    let scene = try shown { try $0.add("ses_a", busy: 500, written: 900, claimed: 500) }

    let reading = scene.read([Self.service, window, Self.detached])

    #expect(reading.sessions.map(\.id.value) == ["ses_w", "ses_a"])
    #expect(reading.session("ses_w")?.mayShow?.id.value == "ses_a")
    #expect(reading.session("ses_w")?.state == .unknown)
    #expect(reading.session("ses_w")?.markers == [Scene.marker: ["ses_w"]])
    #expect(reading.session("ses_a")?.state == .working)
    #expect(reading.session("ses_a")?.markers == [Scene.marker: ["ses_a"]])
  }

  @Test func `so is one the shared server runs something for`() throws {
    let scene = try shown { try $0.add("ses_a", busy: 500, idle: 600) }

    let reading = scene.read([Self.service, window, Self.served, Self.detached])

    #expect(reading.sessions.map(\.id.value) == ["ses_w", "ses_a"])
    #expect(reading.session("ses_w")?.mayShow?.id.value == "ses_a")
    #expect(reading.session("ses_w")?.markers == [Scene.marker: ["ses_w"]])
    #expect(reading.session("ses_a")?.branches.map(\.pid) == [30])
  }

  @Test func `one that has only left something running is the window's that may show it`() throws {
    let scene = try shown { try $0.add("ses_a", busy: 500, idle: 600) }

    let reading = scene.read([Self.service, window, Self.detached])

    #expect(reading.sessions.map(\.id.value) == ["ses_w"])
    #expect(reading.session("ses_w")?.markers == [Scene.marker: ["ses_w", "ses_a"]])
  }

  @Test func `one a window shows has no other Session, whatever it does`() throws {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", busy: 500, written: 900, claimed: 500)

    let reading = scene.read([
      Self.service, Scene.window(10, ["--session", "ses_a"]), Self.served, Self.detached,
    ])

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(reading.session("ses_a")?.ownsRoot == true)
    #expect(reading.session("ses_a")?.branches.map(\.pid) == [30])
  }

  @Test func `a tool in the shared server is a sign of life for a window's conversation too`()
    throws
  {
    let scene = try OpenCodeScene()
    try Self.running(written: 5)(scene.home)
    let window = Scene.window(10, ["--session", "ses_a"])

    #expect(
      scene.read([Self.service, window], at: Self.now).session("ses_a")?.state == .unknown)
    #expect(
      scene.read([Self.service, window, Self.served], at: Self.now).session("ses_a")?.state
        == .working)
  }

  @Test func `the server of a window that may show it may lead its run`() throws {
    // The shared server was started later, so it cannot.
    let scene = try OpenCodeScene()
    try Self.running(written: 0.1)(scene.home)
    let lost = [Scene.window(10), Scene.server(11, of: 10)]
    let later = Scene.service(20, at: 9000)

    // That alone tells nothing beyond what the window says: it may show this one.
    let alone = scene.read([later] + lost, at: Self.now)
    #expect(alone.sessions.map(\.id.value) == ["pid-10"])
    #expect(alone.sessions.first?.mayShow?.id.value == "ses_a")

    let reading = scene.read([later, Self.detached] + lost, at: Self.now)
    #expect(reading.session("ses_a")?.state == .working)
  }

  @Test func `so may that of a window in its folder which shows another one by now`() throws {
    // That works as well, so nothing says that the window has gone back to `ses_a`.
    let servers = [window, Scene.server(11, of: 10), Scene.service(20, at: 9000)]
    func scene(written hours: Double) throws -> OpenCodeScene {
      let scene = try OpenCodeScene()
      try scene.home.add("ses_w", busy: 7200, written: Self.now, claimed: 7200)
      try Self.running(written: hours)(scene.home)
      return scene
    }

    let reading = try scene(written: 0.1).read(servers + [Self.detached], at: Self.now)
    #expect(reading.sessions.map(\.id.value) == ["ses_w", "ses_a"])
    #expect(reading.session("ses_w")?.mayShow == nil)
    #expect(reading.session("ses_a")?.state == .working)

    // It is silent. A window that was opened after its run began may show what came of it.
    let silent = try scene(written: 5)
    let lost = Scene.window(12, at: 10_000)
    #expect(
      silent.read(servers + [Self.detached], at: Self.now).sessions.map(\.id.value) == ["ses_w"])
    let both = silent.read(servers + [lost, Self.detached], at: Self.now)
    #expect(both.session("pid-12")?.mayShow?.id.value == "ses_a")
    #expect(both.session("ses_a")?.state == .unknown)
  }
}
