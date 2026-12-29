import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What a conversation is doing, told from what OpenCode wrote down and from what runs. Every
/// conversation here is made up.
struct OpenCodeStateTests {
  typealias Scene = OpenCodeScene

  static let hour = 3600.0

  let scene: OpenCodeScene
  var home: OpenCodeHome { scene.home }
  let window = OpenCodeScene.window(10, ["--session", "ses_a"])
  let server = OpenCodeScene.server(11, of: 10)

  init() throws {
    scene = try OpenCodeScene()
  }

  func after(_ seconds: Double) -> Date { epoch.addingTimeInterval(seconds) }

  /// What the Session of conversation `ses_a` is doing.
  func session(_ processes: [ProcessRecord], at now: Double) throws -> Session {
    try #require(scene.read(processes, at: now).session("ses_a"))
  }

  // MARK: Runs

  @Test func `a run that is not over is work, and it goes on now`() throws {
    try home.add("ses_a", busy: 500, idle: 400, written: 900, claimed: 500)

    let session = try session([window, server], at: 1000)

    #expect(session.state == .working)
    #expect(session.lastActivityAt == after(1000))
  }

  @Test func `the shared server can lead a run as well, and one started by hand too`() throws {
    try home.add("ses_a", busy: 500, written: 900, claimed: 500)

    #expect(try session([window, Scene.service(20)], at: 1000).state == .working)
    #expect(try session([window, Scene.window(20, ["serve"])], at: 1000).state == .working)
  }

  @Test func `a run whose server has ended is over with it`() throws {
    try home.add("ses_a", busy: 500, idle: 400, written: 900, claimed: 500)

    // Each of these started after the run, so none of them can lead it.
    for processes in [
      [window], [window, Scene.server(11, of: 10, at: 600)], [window, Scene.service(20, at: 600)],
    ] {
      let session = try session(processes, at: 1000)
      #expect(session.state == .idle)
      #expect(session.lastActivityAt == after(500))
    }
  }

  @Test func `the server of another window leads no run of this one`() throws {
    try home.add("ses_a", busy: 500, written: 900, claimed: 500)
    try home.add("ses_b", busy: 100, idle: 200)
    let other = [Scene.window(30, ["-s", "ses_b"]), Scene.server(31, of: 30)]

    #expect(try session([window] + other, at: 1000).state == .idle)
  }

  @Test func `a run another server took over goes on`() throws {
    // The first server ended at 600, and the next one began the run anew.
    try home.add("ses_a", busy: 710, written: 900, claimed: 500)

    #expect(try session([window, Scene.service(20, at: 700)], at: 1000).state == .working)
  }

  // MARK: Silence

  @Test func `a run nothing was seen of for two hours cannot be told from one that hangs`() throws {
    try home.add("ses_a", busy: 500, idle: 400, written: 1000, claimed: 500)

    #expect(try session([window, server], at: 1000 + 2 * Self.hour - 1).state == .working)

    let silent = try session([window, server], at: 1000 + 2 * Self.hour)
    #expect(silent.state == .unknown)
    // It was active until then at least, and nobody can tell for how long after.
    #expect(silent.lastActivityAt == after(1000))
  }

  @Test func `what an agent writes is a sign of life of its conversation`() throws {
    let now = 5 * Self.hour
    try home.add("ses_a", busy: 500, written: 600, claimed: 500)
    #expect(try session([window, server], at: now).state == .unknown)

    try home.add("ses_agent", parent: "ses_a", busy: 510, written: now - 60, claimed: 510)

    #expect(try session([window, server], at: now).state == .working)
  }

  @Test func `a tool that runs is one too, also that of an agent`() throws {
    let now = 5 * Self.hour
    try home.add("ses_a", busy: 500, written: 600, claimed: 500)
    try home.add("ses_agent", parent: "ses_a", busy: 510, idle: 520)
    try home.add("ses_b", busy: 100, idle: 200)
    func state(_ tool: ProcessRecord) throws -> SessionState {
      try session([window, server, tool], at: now).state
    }

    #expect(try state(Scene.tool(12, below: 11, for: "ses_a")) == .working)
    #expect(try state(Scene.tool(12, below: 11, for: "ses_agent")) == .working)
    // Neither what works for another conversation nor what no server runs any more.
    #expect(try state(Scene.tool(12, below: 11, for: "ses_b")) == .unknown)
    #expect(try state(Scene.tool(12, below: 11)) == .unknown)
    #expect(try state(Scene.tool(12, for: "ses_a")) == .unknown)
  }

  @Test func `nothing can be written while the Mac sleeps, so silence counts from its waking`()
    throws
  {
    try home.add("ses_a", busy: 500, written: 1000, claimed: 500)
    let now = 10 * Self.hour
    func state(woke hours: Double?) -> SessionState? {
      Scene.adapter(of: home, woke: hours.map { $0 * Self.hour })
        .read(Scene.snapshot([window, server], at: now), remembering: .empty)
        .session("ses_a")?.state
    }

    #expect(state(woke: nil) == .unknown)
    #expect(state(woke: 7.9) == .unknown)
    #expect(state(woke: 8.1) == .working)
  }

  // MARK: Agents

  @Test func `an agent that still runs is background work, however long ago the answer was`() throws
  {
    let now = 5 * Self.hour
    try home.add("ses_a", busy: 500, idle: 600)
    try home.add("ses_agent", parent: "ses_a", busy: 550, idle: 560)
    try home.add("ses_below", parent: "ses_agent", busy: 570, written: now - 10, claimed: 570)

    let session = try session([window, server], at: now)

    #expect(session.state == .background)
    #expect(session.lastActivityAt == after(now))
  }

  @Test func `once everything is over the last of it is the last activity`() throws {
    try home.add("ses_a", busy: 500, idle: 600, written: 5000)
    try home.add("ses_agent", parent: "ses_a", busy: 550, idle: 700)

    let session = try session([window, server], at: 9000)

    #expect(session.state == .idle)
    // Not when somebody gave it another title.
    #expect(session.lastActivityAt == after(700))
  }

  // MARK: Questions

  @Test func `a question waits for its answer for as long as it takes`() throws {
    let now = 9 * Self.hour
    try home.add("ses_a", busy: 500, idle: 400, written: Self.hour, claimed: 500)
    try home.addMessage(of: "ses_a", tools: [("question", "running")])

    let session = try session([window, server], at: now)

    #expect(session.state == .waiting)
    // Since the question was asked, not since the run began.
    #expect(session.lastActivityAt == after(Self.hour))
  }

  @Test func `a question nobody can get the answer to any more is not waiting`() throws {
    try home.add("ses_a", busy: 500, written: 900, claimed: 500)
    try home.addMessage(of: "ses_a", tools: [("question", "running")])

    #expect(try session([window, Scene.server(11, of: 10, at: 600)], at: 1000).state == .idle)
  }

  @Test func `after the answer the conversation works again`() throws {
    try home.add("ses_a", busy: 500, written: 900, claimed: 500)
    try home.addMessage(of: "ses_a", tools: [("question", "completed")])

    #expect(try session([window, server], at: 1000).state == .working)
  }

  // MARK: Times nobody can read

  /// That is not the same as a conversation in which nothing has happened.
  @Test(arguments: OpenCodeHome.otherTimes.keys.sorted())
  func `nobody can tell what one does whose times cannot be read`(form: String) throws {
    try home.add("ses_a", title: "Fix the login", busy: 500, idle: 600)
    #expect(try session([window, server], at: 1000).state == .idle)
    try home.hideTimes(of: "ses_a", as: form)

    func check(_ processes: [ProcessRecord]) throws {
      let session = try session(processes, at: 1000)
      #expect(session.state == .unknown)
      #expect(session.lastActivityAt == nil)
      #expect(session.title == "Fix the login")
      #expect(session.resumeCommand == "opencode --session ses_a")
    }
    try check([window, server])
    try check([window, server, Scene.tool(12, below: 11, for: "ses_a")])

    // Whatever else is written down about it, and in whichever way.
    try home.change("UPDATE session_v2 SET time_suspended = time_busy")
    try check([window, server])
    try check([window, server, Scene.tool(12, below: 11, for: "ses_a")])
    try home.addMessage(of: "ses_a", tools: [("question", "running")])
    try check([window, server])
    try home.change("UPDATE session_v2 SET time_busy = time_updated, time_idle = time_updated")
    try check([window, server])
  }

  @Test func `one whose agent has such a time may have been at work since`() throws {
    try home.add("ses_a", busy: 500, idle: 600)
    try home.add("ses_agent", parent: "ses_a", busy: 510, idle: 520)
    try home.hideTimes(of: "ses_agent")

    let session = try session([window, server], at: 1000)

    #expect(session.state == .unknown)
    #expect(session.lastActivityAt == nil)
  }

  @Test func `everything else is as well known as before`() throws {
    for id in ["ses_a", "ses_b", "ses_c"] { try home.add(id, busy: 500, idle: 600) }
    try home.add("ses_d", busy: 700, written: 900, claimed: 700)
    try home.hideTimes(of: "ses_b", "ses_c")
    let windows = [
      window, server, Scene.window(30, ["-s", "ses_b"]), Scene.window(40, ["-s", "ses_d"]),
    ]

    let reading = scene.read(windows + [Scene.service(20)])

    #expect(reading.session("ses_a")?.state == .idle)
    #expect(reading.session("ses_a")?.lastActivityAt == after(600))
    #expect(reading.session("ses_a")?.mayShow == nil)
    #expect(reading.session("ses_b")?.state == .unknown)
    #expect(reading.session("ses_d")?.state == .working)
    #expect(reading.sessions.count == 3)
  }

  // MARK: A database that cannot be read

  /// Ways in which the database gives no answer.
  static let failures: [(name: String, break: @Sendable (OpenCodeHome) throws -> Void)] = [
    ("missing", { try FileManager.default.removeItem(at: $0.folder) }),
    ("another shape", { try $0.change("ALTER TABLE session_v2 RENAME COLUMN time_busy TO busy") }),
    ("another table", { try $0.change("ALTER TABLE session_message RENAME TO message") }),
    (
      "damaged",
      {
        let size = try Data(contentsOf: $0.file).count
        for name in try $0.files().keys {
          try FileManager.default.removeItem(at: $0.folder.appendingPathComponent(name))
        }
        try Data(repeating: 7, count: size).write(to: $0.file)
      }
    ),
  ]

  @Test(arguments: failures.map(\.name))
  func `without its database a window is known by what was learned before`(failure: String) throws {
    try home.add("ses_a", in: "/work/beta", title: "Fix the login", busy: 100, idle: 200)
    let kept = Scene.window(20, ["--auto"])
    let others = [Scene.window(30, ["-s", "ses_b"]), Scene.window(40)]
    let tool = Scene.tool(22, below: 21, for: "ses_a")
    let before = [kept, Scene.server(21, of: 20), tool] + others
    let memory = Memory.after(scene.read(before), of: before, at: 1000)
    #expect(memory.sessions.keys.map(\.value).sorted() == ["pid-30", "pid-40", "ses_a"])
    try #require(Self.failures.first { $0.name == failure }).break(home)

    // The app was started anew, so it has not opened the file before.
    let reading = Scene.adapter(of: home)
      .read(Scene.snapshot([kept] + others, at: 1010), remembering: memory)

    let session = try #require(reading.session("ses_a"))
    #expect(session.root == kept.key)
    #expect(session.state == .unknown)
    #expect(session.title == "Fix the login")
    #expect(session.project == Project(root: "/work/beta"))
    #expect(session.lastActivityAt == nil)
    #expect(session.resumeCommand == "opencode --session ses_a --auto")
    #expect(session.markers == [Scene.marker: ["ses_a"]])
    // What a window was started with is all there is to know about one nobody could place.
    #expect(reading.session("ses_b")?.state == .unknown)
    #expect(reading.session("ses_b")?.project == Project(root: "/work/alpha"))
    #expect(reading.session("pid-40")?.state == .unknown)
    #expect(reading.session("pid-40")?.resumeCommand == nil)
    #expect(reading.session("pid-40")?.markers == [:])
    #expect(reading.sessions.count == 3)
  }

  @Test func `a database somebody holds is read again once it is let go`() throws {
    try home.add("ses_a", title: "Fix the login", busy: 100, idle: 200)
    let owner = try Database(url: home.file)
    try owner.execute("PRAGMA journal_mode = DELETE; BEGIN EXCLUSIVE")

    #expect(try session([window], at: 1000).state == .unknown)

    try owner.execute("COMMIT")
    #expect(try session([window], at: 1000).state == .idle)
  }

  @Test func `looking changes nothing in the folder of OpenCode`() throws {
    try home.add("ses_a", busy: 500, written: 900, claimed: 500)
    try home.addMessage(of: "ses_a", tools: [("question", "running")])
    try home.setClaudeSession("uuid-1", of: "ses_a")
    let before = try home.files()

    for now in [1000, 1010, 9000.0] {
      _ = scene.read(
        [window, server, Scene.tool(12, below: 11, for: "ses_a", claude: "uuid-2")], at: now)
    }

    let after = try home.files()
    #expect(after["opencode.db"] == before["opencode.db"])
    #expect(after["opencode.db-wal"] ?? Data() == before["opencode.db-wal"] ?? Data())
    #expect(Set(after.keys).isSubset(of: ["opencode.db", "opencode.db-shm", "opencode.db-wal"]))
  }
}
