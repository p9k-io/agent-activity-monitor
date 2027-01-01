import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What a person has open in the desktop application of OpenCode is not left behind, however long
/// ago somebody worked in it. Every conversation here is made up.
struct OpenCodeDesktopTests {
  typealias Scene = OpenCodeScene

  static let hour = 3600.0
  /// When somebody looks.
  static let now = 10 * hour
  static let claude = "00000000-0000-4000-8000-000000000001"

  let home: OpenCodeHome

  init() throws {
    home = try OpenCodeHome()
  }

  // MARK: What is open

  @Test func `the conversations in the tabs of all its windows are open`() throws {
    // One tab is not sent yet, one is of a server elsewhere, and one is of a kind nobody knows.
    let others = """
      {"type":"draft","server":"sidecar","directory":"/work/alpha","draftID":"d1"},
      {"type":"session","server":"https://example.com","sessionId":"ses_far"},
      {"type":"something","more":{"a":1}}
      """
    try home.setTabs([
      "w1": "\(OpenCodeHome.tab("ses_a")),\(others)", "w2": OpenCodeHome.tab("ses_b"),
    ])

    #expect(
      OpenCodeDesktop(home: home.url, channel: .stable).conversations() == ["ses_a", "ses_b"])
  }

  /// It has the shared one unless it says something else.
  @Test func `a tab that does not say on which server is open`() throws {
    try home.setTabs([
      "w1": """
      {"type":"session","sessionId":"ses_a"},{"type":"session","server":null,"sessionId":"ses_b"},
      {"type":"session","server":"","sessionId":"ses_c"},{"type":"draft","sessionId":"ses_d"}
      """
    ])

    #expect(
      OpenCodeDesktop(home: home.url, channel: .stable).conversations() == ["ses_a", "ses_b"])
  }

  /// One layout shows a conversation and opens no tab for it, so the tabs say nothing about what is
  /// open, whether there are some or not.
  @Test func `without tabs nobody can tell what is open`() throws {
    try home.openInApp("ses_a")
    let desktop = OpenCodeDesktop(home: home.url, channel: .stable)

    for layout in ["horizontal", "inbox", "vertical", "inbox", "a new one"] {
      try home.setLayout(layout)
      #expect(desktop.conversations() == (layout == "inbox" ? nil : ["ses_a"]), "\(layout)")
    }
    try home.setLayout("inbox")
    try home.openInApp()
    #expect(desktop.conversations() == nil)
    // Where no window is, nothing is on show.
    try home.setWindows(#"{"windowIds":[]}"#)
    #expect(desktop.conversations() == [])
  }

  @Test(arguments: [
    "{}", "null", #"["inbox"]"#, #""inbox""#, #"{"tabLayout":"inbox"}"#, #"{"appearance":"inbox"}"#,
    #"{"appearance":{"mono":"inbox"}}"#, #"{"appearance":{"tabLayout":null}}"#,
    #"{"appearance":{"tabLayout":["inbox"]}}"#, #"{"appearance":{"tabLayout":{"inbox":1}}}"#,
    #"{"general":{"tabLayout":"inbox"}}"#,
  ])
  func `whoever has not chosen that layout has tabs`(settings: String) throws {
    try home.openInApp("ses_a")
    try home.setSettings(settings)
    // Other rows with such a word say something else.
    let layout = #"{"appearance":{"tabLayout":"inbox"}}"#
    try home.setRow("opencode.global.dat", "settings.v3", layout)
    try home.setRow("default.dat", "settings.v2", layout)

    #expect(OpenCodeDesktop(home: home.url, channel: .stable).conversations() == ["ses_a"])
  }

  @Test func `nothing is read but one row for each window and one word of the settings`() throws {
    // Whoever asks for the value of another row gets an error instead of what somebody wrote. The
    // settings are in the form SQLite has for itself. It finds the word in there, and whoever takes
    // the whole of them has something that nobody can read.
    try home.setTabs(["w1": OpenCodeHome.tab("ses_a"), "w2": OpenCodeHome.tab("ses_b")])
    try home.setLayout("vertical")
    for closed in ["w0", "w3"] {
      try home.setRow("opencode.window.\(closed).dat", "tabs", "[\(OpenCodeHome.tab("ses_x"))]")
    }
    try home.setRow("opencode.window.w1.dat", "draft", "text nobody has sent")
    try Database(url: home.desktopFile).execute(
      """
      ALTER TABLE state RENAME TO kept;
      CREATE VIEW state AS SELECT name, key,
        CASE WHEN key = 'tabs' AND name IN ('opencode.window.w1.dat', 'opencode.window.w2.dat')
            THEN value
          WHEN key = 'settings.v3' AND name = 'default.dat' THEN jsonb(value)
          ELSE abs(-9223372036854775807 - 1) END AS value
        FROM kept;
      """)
    #expect(throws: StoreError.self) {
      try Database(url: home.desktopFile).rows("SELECT value FROM state") { $0.text(0) }
    }

    #expect(
      OpenCodeDesktop(home: home.url, channel: .stable).conversations() == ["ses_a", "ses_b"])
  }

  @Test func `a window that has noted no tabs yet has none`() throws {
    try home.openInApp("ses_a")
    try home.setWindows(#"{"windowIds":["w1","w2"]}"#)
    #expect(OpenCodeDesktop(home: home.url, channel: .stable).conversations() == ["ses_a"])

    try home.setWindows(#"{"windowIds":[]}"#)
    #expect(OpenCodeDesktop(home: home.url, channel: .stable).conversations() == [])
  }

  @Test func `what changes is known at the next look`() throws {
    let desktop = OpenCodeDesktop(home: home.url, channel: .stable)
    #expect(desktop.conversations() == nil)

    try home.openInApp("ses_a")
    #expect(desktop.conversations() == ["ses_a"])
    try home.openInApp("ses_b", "ses_c")
    #expect(desktop.conversations() == ["ses_b", "ses_c"])
    try home.setTabs(["w1": "", "w22": OpenCodeHome.tab("ses_d")])
    #expect(desktop.conversations() == ["ses_d"])

    // Another file takes the place of this one, whether somebody looks meanwhile or not.
    for (next, looksMeanwhile) in [("ses_e", false), ("ses_f", true)] {
      for file in ["drafts.sqlite", "drafts.sqlite-wal", "drafts.sqlite-shm"] {
        try? FileManager.default.removeItem(at: home.desktopFolder.appendingPathComponent(file))
      }
      if looksMeanwhile { #expect(desktop.conversations() == nil) }
      try home.openInApp(next)
      #expect(desktop.conversations() == [next])
    }
  }

  /// Something about the files that is not as it should be.
  struct Flaw: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let make: @Sendable (OpenCodeHome) throws -> Void
  }

  static let flaws = [
    Flaw(testDescription: "nothing is there") {
      try FileManager.default.removeItem(at: $0.desktopFolder)
    },
    Flaw(testDescription: "there is no list of windows") {
      try FileManager.default.removeItem(
        at: $0.desktopFolder.appendingPathComponent("opencode.settings"))
    },
    Flaw(testDescription: "the settings are something else") { try $0.setWindows("windowIds") },
    Flaw(testDescription: "the settings have no windows") { try $0.setWindows(#"{"other":1}"#) },
    Flaw(testDescription: "the windows have another shape") {
      try $0.setWindows(#"{"windowIds":[{"id":"w1"}]}"#)
    },
    Flaw(testDescription: "no window has any tabs noted") {
      try $0.setWindows(#"{"windowIds":["w8","w9"]}"#)
    },
    Flaw(testDescription: "there is no database") {
      try FileManager.default.removeItem(at: $0.desktopFile)
    },
    Flaw(testDescription: "the table has another name") {
      try Database(url: $0.desktopFile).execute("ALTER TABLE state RENAME TO states")
    },
    Flaw(testDescription: "a column has another name") {
      try Database(url: $0.desktopFile).execute("ALTER TABLE state RENAME COLUMN value TO data")
    },
    Flaw(testDescription: "the tabs are something else") {
      try $0.setRow("opencode.window.w1.dat", "tabs", "not JSON")
    },
    Flaw(testDescription: "the tabs are not a list") {
      try $0.setRow("opencode.window.w1.dat", "tabs", #"{"tabs":[]}"#)
    },
    Flaw(testDescription: "a tab has another shape") { try $0.setTabs(["w1": #""ses_a""#]) },
    Flaw(testDescription: "a tab does not say what it is") {
      try $0.setTabs(["w1": #"{"server":"sidecar","sessionId":"ses_a"}"#])
    },
    Flaw(testDescription: "a tab does not say which conversation it is of") {
      try $0.setTabs(["w1": #"{"type":"session","server":"sidecar","session":"ses_a"}"#])
    },
    Flaw(testDescription: "what somebody has chosen inside it is something else") {
      try $0.setSettings("not JSON")
    },
    Flaw(testDescription: "one of several windows cannot be read") {
      try $0.setTabs(["w1": OpenCodeHome.tab("ses_a"), "w2": "{"])
    },
  ]

  @Test(arguments: flaws)
  func `nobody can tell what is open`(when flaw: Flaw) throws {
    try home.openInApp("ses_a")
    let desktop = OpenCodeDesktop(home: home.url, channel: .stable)
    #expect(desktop.conversations() == ["ses_a"])
    try flaw.make(home)

    #expect(desktop.conversations() == nil)
    #expect(OpenCodeDesktop(home: home.url, channel: .stable).conversations() == nil)
  }

  /// What stands there is what was open on the day of the update.
  @Test func `the list counts no more once a newer application has one of its own`() throws {
    try home.openInApp("ses_a")
    let desktop = OpenCodeDesktop(home: home.url, channel: .stable)
    #expect(desktop.conversations() == ["ses_a"])

    try home.updateApp()

    #expect(desktop.conversations() == nil)
    #expect(OpenCodeDesktop(home: home.url, channel: .stable).conversations() == nil)
    // Nor does it say that nothing is open.
    try home.setWindows(#"{"windowIds":[]}"#)
    #expect(desktop.conversations() == nil)
  }

  @Test func `nobody can tell either while somebody else holds the file`() throws {
    try home.openInApp("ses_a")
    try Database(url: home.desktopFile).execute("PRAGMA journal_mode = DELETE")
    let desktop = OpenCodeDesktop(home: home.url, channel: .stable)
    let other = try Database(url: home.desktopFile)
    try other.execute("BEGIN EXCLUSIVE")

    #expect(desktop.conversations() == nil)

    try other.execute("COMMIT")
    #expect(desktop.conversations() == ["ses_a"])
  }

  @Test func `nothing is written, whether the application has the file open or not`() throws {
    try home.openInApp("ses_a")
    let application = try Database(url: home.desktopFile)
    try application.execute("UPDATE state SET value = '[\(OpenCodeHome.tab("ses_b"))]'")
    let files = try home.files(in: home.desktopFolder)
    // The files as an application that crashed leaves them behind. Whoever may write and closes
    // such a file last tidies it up.
    let crashed = try OpenCodeHome()
    try crashed.setWindows("{}")
    // How everybody who has the file open takes turns is no part of what it holds.
    let held = files.filter { !$0.key.hasSuffix("-shm") }
    for (name, data) in held {
      try data.write(to: crashed.desktopFolder.appendingPathComponent(name))
    }

    for home in [home, crashed] {
      do {
        let desktop = OpenCodeDesktop(home: home.url, channel: .stable)
        for _ in 1...2 { #expect(desktop.conversations() == ["ses_b"]) }
      }
      let after = try home.files(in: home.desktopFolder)
      #expect(after.filter { !$0.key.hasSuffix("-shm") } == held)
    }
  }

  // MARK: What that means for a conversation

  /// A Mac on which `ses_a` was over long ago and has left something running, and so has `ses_b` in
  /// another folder.
  func scene() throws -> OpenCodeScene {
    try home.add("ses_a", busy: Self.now - 5 * Self.hour, idle: Self.now - 4 * Self.hour)
    try home.add("ses_agent", parent: "ses_a", idle: Self.now - 4 * Self.hour)
    try home.add(
      "ses_b", in: "/work/beta", busy: Self.now - 5 * Self.hour, idle: Self.now - 4 * Self.hour)
    return OpenCodeScene(sharing: home)
  }
  let service = OpenCodeScene.service(20)
  let left = [
    OpenCodeScene.tool(50, for: "ses_agent"),
    OpenCodeScene.tool(51, for: "ses_b", in: "/work/beta"),
  ]

  @Test func `one that is open there is a Session however long ago it was at work`() throws {
    let scene = try scene()
    try home.openInApp("ses_a")

    let reading = scene.read([service, Scene.app()] + left, at: Self.now)

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(reading.session("ses_a")?.isOpenInApp == true)
    #expect(reading.session("ses_a")?.state == .idle)
    #expect(reading.session("ses_a")?.root == service.key)
    #expect(reading.unknownMarkers == [:])
  }

  @Test func `what is in its list counts only while it runs`() throws {
    let scene = try scene()
    try home.openInApp("ses_a")

    #expect(scene.read([service] + left, at: Self.now).sessions == [])
    // A helper of it, or another program by that name, is not the application.
    let helper = ProcessRecord.make(
      91, path: "/Applications/OpenCode.app/Contents/MacOS/OpenCode Helper", terminal: false)
    #expect(scene.read([service, helper] + left, at: Self.now).sessions == [])
    #expect(scene.read(left, at: Self.now).unknownMarkers == [:])
  }

  @Test func `one that is open there and has nothing to see is no Session`() throws {
    let scene = try scene()
    try home.openInApp("ses_a")
    // It has opened an application, and that runs for everybody.
    let opened = ProcessRecord.make(
      52, path: "/Applications/Containers.app/Contents/MacOS/Containers", terminal: false,
      markers: [Scene.marker: "ses_a"])

    let reading = scene.read([service, Scene.app(), left[1], opened], at: Self.now)

    #expect(reading.sessions == [])
    #expect(reading.unknownMarkers == [:])
  }

  @Test func `an agent that is open there keeps its conversation`() throws {
    let scene = try scene()
    try home.openInApp("ses_agent")

    let reading = scene.read([service, Scene.app()] + left, at: Self.now)

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(reading.session("ses_a")?.isOpenInApp == true)
  }

  /// Whether the database can be read or not.
  @Test(arguments: [true, false])
  func `one with a window may be open there as well`(hasDatabase: Bool) throws {
    let scene = try scene()
    if !hasDatabase { try FileManager.default.removeItem(at: home.folder) }
    let processes = [
      service, Scene.window(10, ["--session", "ses_a"]),
      Scene.window(11, ["--session", "ses_b"], in: "/work/beta"),
    ]
    func open(_ application: ProcessRecord...) -> [String] {
      scene.read(processes + application, at: Self.now).sessions
        .filter { $0.isOpenInApp == true }.map(\.id.value)
    }

    try home.openInApp("ses_a")
    #expect(open(Scene.app()) == ["ses_a"])
    #expect(open() == [])
    // That nobody can tell does not make it open, nor does it say that it is not.
    try home.setWindows("something else")
    #expect(open(Scene.app()) == [])
    #expect(
      scene.read(processes + [Scene.app()], at: Self.now).sessions.map(\.isOpenInApp)
        == [nil, nil])
  }

  static let secrets = [
    Flaw(testDescription: "the windows cannot be read") { try $0.setWindows("something else") },
    Flaw(testDescription: "the layout has no tabs") {
      try $0.openInApp()
      try $0.setLayout("inbox")
    },
  ]

  @Test(arguments: secrets)
  func `while nobody can tell what is open, anything may be, from any folder`(
    because flaw: Flaw
  ) throws {
    let scene = try scene()
    try flaw.make(home)

    let reading = scene.read([service, Scene.app()] + left, at: Self.now)
    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    #expect(reading.sessions.allSatisfy { $0.isOpenInApp == nil && !$0.ownsRoot })

    // One without anything to see stays none, and without the application nobody asks.
    #expect(
      scene.read([service, Scene.app(), left[0]], at: Self.now).sessions.map(\.id.value)
        == ["ses_a"])
    #expect(scene.read([service] + left, at: Self.now).sessions == [])
  }

  /// The one that was in a tab then may have been closed since, and the other one opened.
  @Test func `after an update of the application nobody can tell either`() throws {
    let scene = try scene()
    try home.openInApp("ses_a")
    try home.updateApp()

    let reading = scene.read([service, Scene.app()] + left, at: Self.now)
    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    #expect(reading.sessions.map(\.isOpenInApp) == [nil, nil])

    // Nothing is open in an application that has quit.
    #expect(scene.read([service] + left, at: Self.now).sessions == [])
  }

  // MARK: Without a server

  @Test func `without a server what is open there is in doubt, with its agents`() throws {
    let scene = try scene()
    try home.setClaudeSession(Self.claude, of: "ses_a")
    try home.openInApp("ses_a")
    let tool = Scene.tool(52, claude: Self.claude)

    let reading = scene.read([Scene.app(), tool] + left, at: Self.now)
    #expect(reading.sessions == [])
    #expect(
      reading.unknownMarkers
        == [Scene.marker: ["ses_agent"], Scene.claudeMarker: [Self.claude]])
    // Also when that is all there is of OpenCode.
    #expect(
      scene.read([Scene.app(), tool], at: Self.now).unknownMarkers
        == [Scene.claudeMarker: [Self.claude]])
  }

  @Test func `without a server and without the list all of them are in doubt`() throws {
    let scene = try scene()
    try home.setWindows("something else")

    #expect(
      scene.read([Scene.app()] + left, at: Self.now).unknownMarkers
        == [Scene.marker: ["ses_agent", "ses_b"]])
  }

  @Test func `a conversation nobody knows is in doubt while the application runs`() throws {
    let scene = try scene()
    try home.openInApp("ses_a")
    let tool = Scene.tool(52, for: "ses_x")

    #expect(scene.read([tool], at: Self.now).unknownMarkers == [:])
    #expect(
      scene.read([Scene.app(), tool], at: Self.now).unknownMarkers == [Scene.marker: ["ses_x"]])
  }
}
