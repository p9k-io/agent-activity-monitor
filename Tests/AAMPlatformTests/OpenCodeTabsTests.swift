import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What a window in a terminal has in its tabs is not left behind, however long ago somebody worked
/// in it. Every conversation here is made up.
struct OpenCodeTabsTests {
  typealias Scene = OpenCodeScene
  typealias Lists = OpenCodeTabs.Lists

  static let hour = 3600.0
  /// When somebody looks.
  static let now = 10 * hour

  let home: OpenCodeHome

  init() throws {
    home = try OpenCodeHome()
  }

  // MARK: What is in the tabs

  @Test func `each folder has its tabs, and some are in all of them`() throws {
    try home.setTabs(
      inFolders: ["/work/alpha": ["ses_a", "ses_b"], "/work/beta": ["ses_c"], "/work/gamma": []],
      everywhere: ["ses_d"])

    let lists = try #require(OpenCodeTabs(home: home.url).lists())

    #expect(lists.conversations(in: "/work/alpha") == ["ses_a", "ses_b", "ses_d"])
    #expect(lists.conversations(in: "/work/beta") == ["ses_c", "ses_d"])
    #expect(lists.conversations(in: "/work/gamma") == ["ses_d"])
    for folder in ["/work", "/work/alpha/app", "/work/alpha/"] {
      #expect(lists.conversations(in: folder) == ["ses_d"], "\(folder)")
    }
    // Whoever hides its folder may be in any.
    #expect(lists.conversations(in: nil) == ["ses_a", "ses_b", "ses_c", "ses_d"])
  }

  /// Each channel has a folder of its own, and each server that was named a file of its own.
  @Test func `the tabs of all channels and servers are taken together`() throws {
    try home.setTabs(inFolders: ["/work/alpha": ["ses_a"]])
    try home.setTabs(
      inFolders: ["/work/alpha": ["ses_b"], "/work/beta": ["ses_c"]], everywhere: ["ses_d"],
      file: "latest/tui/tabs-localhost-4096.json")
    try home.setTabs(
      inFolders: ["/work/alpha": ["ses_e"]], everywhere: ["ses_f"], file: "beta/tui/tabs.json")
    // None of these is a list of tabs, so nobody opens them.
    for other in [
      "service.json", "tabs.json", "latest/tabs.json", "latest/tui/home.json",
      "latest/tui/tabs.json.7.tmp", "latest/tui/more/tabs.json", "latest/locks/tabs.json",
    ] {
      try home.setTabs("something else", file: other)
    }

    let lists = try #require(OpenCodeTabs(home: home.url).lists())

    #expect(
      lists.conversations(in: "/work/alpha") == ["ses_a", "ses_b", "ses_d", "ses_e", "ses_f"])
    #expect(lists.conversations(in: "/work/beta") == ["ses_c", "ses_d", "ses_f"])
  }

  @Test func `without such a file no tab is known, and that is an answer`() throws {
    let tabs = OpenCodeTabs(home: home.url)
    #expect(tabs.lists() == Lists())

    for folder in ["", "latest", "latest/tui"] {
      try home.scratch.directory(".local/state/opencode/\(folder)")
      #expect(tabs.lists() == Lists(), "\(folder)")
    }
  }

  @Test func `what changes in the tabs is known at the next look`() throws {
    let tabs = OpenCodeTabs(home: home.url)
    func open() -> Set<String>? { tabs.lists()?.conversations(in: "/work/alpha") }
    #expect(open() == [])

    for next in [["ses_a"], ["ses_b", "ses_c"], [], ["ses_d"]] {
      try home.setTabs(inFolders: ["/work/alpha": next])
      #expect(open() == Set(next))
    }
    let other = "latest/tui/tabs-other.json"
    try home.setTabs(inFolders: ["/work/alpha": ["ses_e"]], file: other)
    #expect(open() == ["ses_d", "ses_e"])
    try FileManager.default.removeItem(at: home.stateFolder.appendingPathComponent(other))
    #expect(open() == ["ses_d"])
    try home.setTabs("{")
    #expect(open() == nil)
    try home.openInTabs("ses_f")
    #expect(open() == ["ses_f"])

    // Where a file was, there may be a channel later.
    try home.setTabs("something else", file: "beta")
    #expect(open() == ["ses_f"])
    try FileManager.default.removeItem(at: home.stateFolder.appendingPathComponent("beta"))
    try home.setTabs(inFolders: ["/work/alpha": ["ses_g"]], file: "beta/tui/tabs.json")
    #expect(open() == ["ses_f", "ses_g"])
  }

  @Test(arguments: [("latest/tui/tabs.json", 0), ("latest/tui", 0o100), ("latest", 0o100)])
  func `a file and the names in a folder are read again only when they have changed`(
    place: String, rights: Int
  ) throws {
    let tabs = OpenCodeTabs(home: home.url)
    try home.openInTabs("ses_a")
    #expect(tabs.lists()?.conversations(in: "/work/alpha") == ["ses_a"])

    // Nobody may read it any more. That changes neither its size nor when it was written.
    try Self.restrict(place, to: rights, in: home)
    defer { Self.release(home) }

    #expect(tabs.lists()?.conversations(in: "/work/alpha") == ["ses_a"])
    // The folder of a channel is only gone through, and nobody asks what else is in there.
    #expect((OpenCodeTabs(home: home.url).lists() == nil) == (place != "latest"))
  }

  /// A new version of OpenCode may write something else there, and that stays for as long as the
  /// version does.
  @Test func `one of another shape is gone through again only then as well`() throws {
    let tabs = Array(repeating: #"{"id":"ses_a","title":"Fix the login"}"#, count: 10_000)
    try home.setTabs(#"{"global":{"tabs":[\#(tabs.joined(separator: ","))]},"cwd":{}}"#)
    let reader = OpenCodeTabs(home: home.url)

    let times = (0..<5).map { _ in
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      #expect(reader.lists() == nil)
      return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
    }

    #expect(times.dropFirst().min()! * 3 < times[0])
  }

  /// Leaves everybody only these rights to something in there.
  private static func restrict(_ place: String, to rights: Int = 0, in home: OpenCodeHome) throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: rights], ofItemAtPath: home.stateFolder.appendingPathComponent(place).path
    )
  }

  /// Whoever cannot look into a folder cannot remove it either.
  private static func release(_ home: OpenCodeHome) {
    for place in ["latest", "latest/tui"] { try? restrict(place, to: 0o700, in: home) }
  }

  /// Something about the files that is not as it should be.
  struct Flaw: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let make: @Sendable (OpenCodeHome) throws -> Void
  }

  static let flaws =
    [
      ("the file is empty", ""), ("the file is something else", "not JSON"),
      ("the file is a list", "[]"),
      ("nothing is there for all folders", #"{"cwd":{}}"#),
      ("nothing is there for each folder", #"{"global":{"tabs":[]}}"#),
      ("the folders are a list", #"{"global":{"tabs":[]},"cwd":[]}"#),
      ("a folder has no tabs", #"{"global":{"tabs":[]},"cwd":{"/work/alpha":{"unread":{}}}}"#),
      ("the tabs are something else", #"{"global":{"tabs":{}},"cwd":{}}"#),
      ("a tab has another shape", #"{"global":{"tabs":["ses_a"]},"cwd":{}}"#),
      ("a tab does not say what it shows", #"{"global":{"tabs":[{"title":"a"}]},"cwd":{}}"#),
      ("a tab shows a number", #"{"global":{"tabs":[{"sessionID":7}]},"cwd":{}}"#),
    ].map { name, text in Flaw(testDescription: name) { try $0.setTabs(text) } } + [
      Flaw(testDescription: "one of several files has another shape") {
        try $0.setTabs("{}", file: "beta/tui/tabs-other.json")
      },
      Flaw(testDescription: "nobody may read the file") {
        try $0.setTabs(inFolders: [:])
        try restrict("latest/tui/tabs.json", in: $0)
      },
      Flaw(testDescription: "nobody may look into the folder of the files") {
        try restrict("latest/tui", in: $0)
      },
      Flaw(testDescription: "nobody may look into the folder of a channel") {
        try restrict("latest", in: $0)
      },
    ]

  @Test(arguments: flaws)
  func `nobody can tell what is in the tabs`(when flaw: Flaw) throws {
    try home.openInTabs("ses_a")
    let tabs = OpenCodeTabs(home: home.url)
    #expect(tabs.lists() != nil)
    try flaw.make(home)
    defer { Self.release(home) }

    #expect(tabs.lists() == nil)
    #expect(OpenCodeTabs(home: home.url).lists() == nil)
  }

  @Test func `nothing is written there`() throws {
    try home.openInTabs("ses_a")
    try home.setTabs(inFolders: [:], file: "beta/tui/tabs.json")
    func everything() throws -> [String: Data?] {
      let places = try FileManager.default.subpathsOfDirectory(atPath: home.stateFolder.path)
      return places.reduce(into: [:]) {
        $0[$1] = try? Data(contentsOf: home.stateFolder.appendingPathComponent($1))
      }
    }
    let before = try everything()
    let tabs = OpenCodeTabs(home: home.url)

    for _ in 1...2 { #expect(tabs.lists() != nil) }

    #expect(try everything() == before)
  }

  // MARK: What that means for a conversation

  /// A Mac on which `ses_a` was over long ago and has left something running, and so has `ses_b` in
  /// another folder. In each of the folders somebody has worked in another one since.
  func scene() throws -> OpenCodeScene {
    let (now, hour) = (Self.now, Self.hour)
    for (id, folder) in [("ses_a", "/work/alpha"), ("ses_b", "/work/beta")] {
      try home.add(id, in: folder, busy: now - 6 * hour, idle: now - 5 * hour)
    }
    try home.add("ses_agent", parent: "ses_a", idle: now - 5 * hour)
    for (id, folder) in [("ses_w", "/work/alpha"), ("ses_v", "/work/beta")] {
      try home.add(id, in: folder, busy: now - 4 * hour, idle: now - 3 * hour)
    }
    return OpenCodeScene(sharing: home)
  }
  let service = OpenCodeScene.service(20)
  let left = [
    OpenCodeScene.tool(50, for: "ses_agent"),
    OpenCodeScene.tool(51, for: "ses_b", in: "/work/beta"),
  ]

  /// A window that shows `ses_w` and nothing else, as far as anybody can tell.
  static func window(in folder: String? = "/work/alpha", _ words: String...) -> ProcessRecord {
    Scene.window(10, ["--session", "ses_w"] + words, in: folder, at: now - 2 * hour)
  }

  @Test func `one in a tab beside another one is a Session however long ago it was at work`() throws
  {
    let scene = try scene()
    let processes = [service, Self.window()] + left
    try home.openInTabs("ses_w")
    #expect(scene.read(processes, at: Self.now).sessions.map(\.id.value) == ["ses_w"])

    try home.openInTabs("ses_w", "ses_a")
    let reading = scene.read(processes, at: Self.now)

    #expect(reading.sessions.map(\.id.value) == ["ses_w", "ses_a"])
    #expect(reading.unknownMarkers == [:])
    // The window has not gone on to that one, or nobody could tell what it does.
    #expect(reading.session("ses_w")?.mayShow == nil)
    let session = try #require(reading.session("ses_a"))
    #expect(session.state == .idle)
    #expect(session.root == service.key)
    #expect(!session.ownsRoot)
    // That is what the desktop application has open.
    #expect(session.isOpenInApp == false)
  }

  @Test func `one in a tab that has nothing to see is no Session`() throws {
    let scene = try scene()
    try home.openInTabs("ses_w", "ses_a")

    let reading = scene.read([service, Self.window(), left[1]], at: Self.now)

    #expect(reading.sessions.map(\.id.value) == ["ses_w"])
  }

  @Test func `without a server one in a tab is in doubt, with its agents`() throws {
    let scene = try scene()
    let claude = "00000000-0000-4000-8000-000000000001"
    try home.setClaudeSession(claude, of: "ses_a")
    let processes = [Self.window(), Scene.tool(52, claude: claude)] + left
    #expect(scene.read(processes, at: Self.now).unknownMarkers == [:])

    try home.openInTabs("ses_a")

    #expect(
      scene.read(processes, at: Self.now).unknownMarkers
        == [Scene.marker: ["ses_agent"], Scene.claudeMarker: [claude]])
  }

  @Test func `an agent in a tab keeps its conversation`() throws {
    let scene = try scene()
    try home.openInTabs("ses_agent")

    let reading = scene.read([service, Self.window()] + left, at: Self.now)

    #expect(reading.sessions.map(\.id.value) == ["ses_w", "ses_a"])
  }

  /// The conversations that are open, by those whose processes nobody left behind. A shared server
  /// must make no difference.
  func open(_ processes: ProcessRecord...) throws -> [String] {
    let scene = OpenCodeScene(sharing: home)
    let found = [[], [service]].map { servers in
      var memory = Memory.empty
      let inventory = scene.look(processes + servers + left, at: Self.now, remembering: &memory)
        .inventory
      let orphans = Set(
        inventory.projects.flatMap(\.loose).filter(\.isOrphan).map(\.process.pid))
      return [(50, "ses_a"), (51, "ses_b")].filter { !orphans.contains($0.0) }.map(\.1)
    }
    #expect(found[0] == found[1])
    return found[0]
  }

  @Test func `the tabs of a folder count while a window runs in it`() throws {
    _ = try scene()
    try home.setTabs(inFolders: ["/work/alpha": ["ses_a"], "/work/beta": ["ses_b"]])

    // The lists stay when the last window has closed.
    #expect(try open() == [])
    #expect(try open(Self.window()) == ["ses_a"])
    #expect(try open(Self.window(in: "/work/beta")) == ["ses_b"])
    #expect(try open(Self.window(), Scene.window(11, in: "/work/beta")) == ["ses_a", "ses_b"])
    // A window has the tabs of exactly its folder.
    for folder in ["/work", "/work/alpha/app"] {
      #expect(try open(Self.window(in: folder)) == [], "\(folder)")
    }
    // One that hides its folder may be in any of them.
    #expect(try open(Self.window(in: nil)) == ["ses_a", "ses_b"])
    // One that is connected elsewhere shows what is there, and one that is only asked something
    // shows nothing.
    #expect(try open(Self.window(in: "/work/alpha", "--server=https://example.com")) == [])
    #expect(try open(Self.window(in: "/work/alpha", "--version")) == [])
  }

  @Test func `tabs that all windows share count while there is any window`() throws {
    _ = try scene()
    try home.setTabs(inFolders: [:], everywhere: ["ses_a", "ses_b"])

    #expect(try open() == [])
    #expect(try open(Self.window(in: "/work/gamma")) == ["ses_a", "ses_b"])
    #expect(try open(Self.window(in: "/work/gamma", "--server=https://example.com")) == [])
  }

  @Test func `while nobody can tell, whatever is from the folder of a window may be in a tab`()
    throws
  {
    _ = try scene()
    try home.setTabs("something else")

    #expect(try open() == [])
    #expect(try open(Self.window()) == ["ses_a"])
    #expect(try open(Self.window(in: "/work/beta")) == ["ses_b"])
    #expect(try open(Self.window(in: "/work/gamma")) == [])
    #expect(try open(Self.window(in: nil)) == ["ses_a", "ses_b"])
    #expect(try open(Self.window(in: "/work/alpha", "--server=https://example.com")) == [])
  }
}
