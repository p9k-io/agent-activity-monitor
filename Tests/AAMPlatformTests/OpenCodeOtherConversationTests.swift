import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// OpenCode does not write down when a window goes on to another conversation. All that can be
/// told is which one it may show by now. Every conversation here is made up.
struct OpenCodeOtherConversationTests {
  typealias Scene = OpenCodeScene

  let scene: OpenCodeScene
  var home: OpenCodeHome { scene.home }
  /// Started at 100, on the conversation that was worked in from 200 to 300.
  let window = OpenCodeScene.window(10, ["--session", "ses_a"], at: 100)
  let server = OpenCodeScene.server(11, of: 10, at: 100)

  init() throws {
    scene = try OpenCodeScene()
    try home.add("ses_a", title: "Fix the login", busy: 200, idle: 300)
  }

  func after(_ seconds: Double) -> Date { epoch.addingTimeInterval(seconds) }

  func other(_ id: String, _ title: String? = nil) -> OtherConversation {
    OtherConversation(
      id: SessionID(harness: .openCode, value: id), title: title,
      resumeCommand: "opencode --session \(id)")
  }

  // MARK: Which one

  @Test func `one in the same folder that was worked in later may be on the screen`() throws {
    try home.add("ses_b", title: "Add a search", busy: 400, idle: 500)
    // A server the first one left running still has its marker, so that proves nothing.
    let left = Scene.tool(12, below: 11, for: "ses_a")

    for processes in [[window, server], [window, server, left], [window, Scene.service(20)]] {
      let session = try #require(scene.read(processes).sessions.first)

      #expect(session.id.value == "ses_a")
      #expect(session.title == "Fix the login")
      #expect(session.mayShow == other("ses_b", "Add a search"))
      #expect(session.state == .idle)
      #expect(session.lastActivityAt == after(300))
      #expect(session.resumeCommand == "opencode --session ses_a")
    }
  }

  /// Nobody can tell which of the two was on the screen, so a person needs the way back to both.
  @Test func `either is opened again the way the window was`() throws {
    try home.add("ses_b", busy: 400, idle: 500)
    let window = Scene.window(10, ["--session", "ses_a", "--auto"], at: 100)

    let session = try #require(scene.read([window]).sessions.first)

    #expect(session.resumeCommand == "opencode --session ses_a --auto")
    #expect(session.mayShow?.resumeCommand == "opencode --session ses_b --auto")

    try home.add("ses_c; rm -rf ~", busy: 600, idle: 700)
    let odd = try #require(scene.read([window]).sessions.first?.mayShow)
    #expect(odd.id.value == "ses_c; rm -rf ~")
    #expect(odd.resumeCommand == nil)
  }

  @Test func `the last of several is meant`() throws {
    try home.add("ses_b", busy: 400, idle: 500)
    try home.add("ses_c", busy: 600, idle: 700)
    try home.add("ses_d", busy: 510, idle: 520, written: 900)

    #expect(scene.read([window]).sessions.first?.mayShow == other("ses_c"))
  }

  @Test func `nothing else can be on the screen`() throws {
    // Worked in before the other one, in another folder, for the other one, never worked in, and
    // on the screen of another window.
    try home.add("ses_before", busy: 210, idle: 290)
    try home.add("ses_there", in: "/work/beta", busy: 400, idle: 500)
    try home.add("ses_agent", parent: "ses_a", busy: 220, idle: 230)
    try home.add("ses_new", written: 600)
    try home.add("ses_shown", busy: 700, idle: 800)
    let shown = Scene.window(30, ["--session", "ses_shown"], at: 650)

    let reading = scene.read([window, shown])

    #expect(reading.sessions.count == 2)
    #expect(reading.sessions.map(\.mayShow) == [nil, nil])
  }

  @Test func `one that was over before the window was opened is not on its screen`() throws {
    try home.add("ses_b", busy: 400, idle: 500)

    let later = Scene.window(10, ["--session", "ses_a"], at: 501)
    #expect(scene.read([later]).sessions.first?.mayShow == nil)

    // Two windows on one conversation were opened at different times. Either may have gone on.
    #expect(
      scene.read([Scene.window(9, ["-s", "ses_a"], at: 450), later]).sessions.first?.mayShow
        == other("ses_b"))
  }

  @Test func `a conversation opened from elsewhere may be left for one of either folder`() throws {
    let window = Scene.window(10, ["--session", "ses_a"], in: "/work/beta", at: 100)
    try home.add("ses_b", busy: 400, idle: 500)
    #expect(scene.read([window]).sessions.first?.mayShow == other("ses_b"))

    try home.add("ses_c", in: "/work/beta", busy: 600, idle: 700)
    #expect(scene.read([window]).sessions.first?.mayShow == other("ses_c"))
  }

  @Test func `a window nobody can place says which one it may show`() throws {
    try home.add("ses_old", in: "/work/beta", title: "Tidy up", busy: 10, idle: 90)
    try home.add("ses_b", in: "/work/beta", title: "Add a search", busy: 40, idle: 120)
    let window = Scene.window(10, [], in: "/work/beta", at: 100)

    let session = try #require(scene.read([window]).sessions.first)

    #expect(session.id.value == "pid-10")
    #expect(session.state == .unknown)
    #expect(session.title == nil)
    #expect(session.resumeCommand == nil)
    #expect(session.mayShow == other("ses_b", "Add a search"))
    // Nor can anything be said of one whose folder is hidden.
    #expect(scene.read([Scene.window(10, [], in: nil)]).sessions.first?.mayShow == nil)
  }

  // MARK: What it is doing

  @Test func `while the other one works nobody can tell what the window does`() throws {
    try home.add("ses_b", busy: 400, written: 900, claimed: 400)
    let session = try #require(scene.read([window, server]).sessions.first)
    #expect(session.id.value == "ses_a")
    #expect(session.mayShow == other("ses_b"))
    #expect(session.state == .unknown)
    #expect(session.lastActivityAt == after(300))

    // The same goes for one whose agent works, and for one that may hang.
    try home.change("UPDATE session_v2 SET time_suspended = NULL WHERE id = 'ses_b'")
    #expect(scene.read([window, server]).sessions.first?.state == .idle)
    try home.add("ses_agent", parent: "ses_b", busy: 410, written: 950, claimed: 410)
    #expect(scene.read([window, server]).sessions.first?.state == .unknown)
    #expect(scene.read([window, server], at: 90_000).sessions.first?.state == .unknown)
  }

  @Test func `one that waits for an answer rests like the one before`() throws {
    try home.add("ses_b", busy: 400, written: 450, claimed: 400)
    try home.addMessage(of: "ses_b", tools: [("question", "running")])

    let session = try #require(scene.read([window, server]).sessions.first)

    #expect(session.mayShow == other("ses_b"))
    #expect(session.state == .idle)
  }

  @Test func `a run that began before the window was opened may be on its screen`() throws {
    try home.add("ses_b", busy: 50, written: 60, claimed: 50)

    let reading = scene.read([window, Scene.service(20, at: 0)])

    #expect(reading.sessions.first?.mayShow == other("ses_b"))
    #expect(reading.sessions.first?.state == .unknown)
  }

  @Test func `a run that ended with its server is over there too`() throws {
    try home.add("ses_b", busy: 400, written: 900, claimed: 400)

    let session = try #require(scene.read([window]).sessions.first)

    #expect(session.mayShow == other("ses_b"))
    #expect(session.state == .idle)
  }

  @Test func `the server of any window in the folder may lead it`() throws {
    try home.add("ses_b", busy: 400, written: 900, claimed: 400)
    let lost = [Scene.window(30, [], at: 150), Scene.server(31, of: 30, at: 150)]

    let reading = scene.read([window] + lost)

    #expect(reading.session("ses_a")?.state == .unknown)
    #expect(reading.session("pid-30")?.mayShow == other("ses_b"))
  }

  @Test func `while its own conversation works a window has not gone on`() throws {
    try home.change("UPDATE session_v2 SET time_suspended = time_busy WHERE id = 'ses_a'")
    try home.add("ses_b", busy: 400, written: 900, claimed: 400)

    let session = try #require(scene.read([window, server]).sessions.first)

    #expect(session.state == .working)
    #expect(session.mayShow == nil)
  }
}
