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

  /// Nobody can tell that it was before the one the window is known for either.
  @Test(arguments: OpenCodeHome.otherTimes.keys.sorted())
  func `one whose times nobody can read may be on the screen`(form: String) throws {
    try home.add("ses_b", title: "Add a search", busy: 400, idle: 500)
    let time = try #require(OpenCodeHome.otherTimes[form])
    let times = ["time_updated", "time_busy", "time_idle"].map {
      "\($0) = \(time.replacing("time_updated", with: $0))"
    }
    try home.change(
      "UPDATE session_v2 SET \(times.joined(separator: ", ")) WHERE id = 'ses_b'")

    let session = try #require(scene.read([window, Scene.service(20)]).sessions.first)

    #expect(session.id.value == "ses_a")
    #expect(session.mayShow == other("ses_b", "Add a search"))
    #expect(session.state == .unknown)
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

  // MARK: One that is older than the window

  /// What a window may show that was opened after everybody was done, and that nobody can place.
  func mayShow(
    _ words: [String] = [], in folder: String? = "/work/alpha", beside others: ProcessRecord...
  ) -> OtherConversation? {
    let window = Scene.window(10, words, in: folder, at: 900)
    return scene.read([window] + others).session("pid-10")?.mayShow
  }

  /// `--continue` opens it, and nothing is written before somebody goes on in it.
  @Test(arguments: [["--continue"], ["-c", "--auto"], []])
  func `a window nobody can place may show the last one of its folder, however old that is`(
    words: [String]
  ) throws {
    let window = Scene.window(10, words, at: 900)

    let session = try #require(scene.read([window]).sessions.first)

    #expect(session.id.value == "pid-10")
    #expect(session.mayShow?.id.value == "ses_a")
    #expect(session.mayShow?.title == "Fix the login")
    #expect(session.state == .unknown)
    #expect(session.resumeCommand == nil)
  }

  @Test func `that is the one at the top in exactly its folder that was written last`() throws {
    try home.add("ses_b", busy: 100, idle: 110, written: 500)
    try home.add("ses_agent", parent: "ses_a", busy: 310, written: 600)
    try home.add("ses_there", in: "/work/alpha/app", busy: 700, idle: 800)
    #expect(mayShow() == other("ses_b"))
    #expect(mayShow(in: "/work") == nil)

    // One that is put away is not opened again. Before that nobody could put one away.
    try home.change("ALTER TABLE session_v2 ADD COLUMN time_archived integer")
    let later = OpenCodeScene(sharing: home)
    func last() -> String? {
      later.read([Scene.window(10, at: 900)]).sessions.first?.mayShow?.id.value
    }
    #expect(last() == "ses_b")
    try home.change("UPDATE session_v2 SET time_archived = time_updated WHERE id = 'ses_b'")
    #expect(last() == "ses_a")
    try home.change("UPDATE session_v2 SET time_archived = time_updated")
    #expect(last() == nil)
  }

  @Test func `it may show each of its tabs as well, and the last that was worked in is meant`()
    throws
  {
    try home.add("ses_b", in: "/work/beta", busy: 400, idle: 500)
    try home.add("ses_c", busy: 10, idle: 20)
    #expect(mayShow() == other("ses_a", "Fix the login"))

    try home.setTabs(inFolders: ["/work/alpha": ["ses_c", "ses_b"], "/work/gamma": ["ses_a"]])
    #expect(mayShow() == other("ses_b"))
    #expect(mayShow(in: "/work/gamma") == other("ses_a", "Fix the login"))
    // One whose folder is hidden may have the tabs of any, and one that is connected elsewhere has
    // none of these.
    #expect(mayShow(in: nil) == other("ses_b"))
    #expect(mayShow(["--server=https://example.com"]) == nil)

    // What somebody has worked in since the window was opened counts like any other.
    try home.add("ses_d", busy: 910, idle: 920)
    #expect(mayShow() == other("ses_d"))
  }

  @Test func `what another window is known to show is not what it shows`() throws {
    try home.add("ses_b", busy: 10, idle: 20)
    try home.openInTabs("ses_a", "ses_b")
    #expect(mayShow(beside: Scene.window(30, ["-s", "ses_a"])) == other("ses_b"))
    #expect(
      mayShow(beside: Scene.window(30, ["-s", "ses_a"]), Scene.window(31, ["-s", "ses_b"])) == nil)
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

  /// Of that one nobody knows either whether it rests. No other window is in doubt for it.
  @Test(arguments: OpenCodeHome.otherTimes.keys.sorted())
  func `nor can they while the times of the other one cannot be read`(form: String) throws {
    try home.add("ses_b", busy: 400, idle: 500)
    try home.add("ses_c", busy: 550, idle: 600)
    let windows = [window, server, Scene.window(30, ["--session", "ses_c"], at: 100)]
    #expect(scene.read(windows).session("ses_a")?.state == .idle)
    try home.hideTimes(of: "ses_b", as: form)

    let reading = scene.read(windows)

    let session = try #require(reading.session("ses_a"))
    #expect(session.mayShow == other("ses_b"))
    #expect(session.state == .unknown)
    #expect(session.lastActivityAt == after(300))
    #expect(reading.session("ses_c")?.mayShow == nil)
    #expect(reading.session("ses_c")?.state == .idle)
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
