import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import aam

/// What `aam` prints about Sessions and the engines some of them run in. Everything here is made
/// up.
struct SessionReportTests {
  typealias Scene = OpenCodeScene

  let reading: Reading

  /// A window on `ses_a` in the shared server, `ses_b` there without a window, and Claude Code.
  init() throws {
    let scene = try OpenCodeScene()
    try scene.home.add("ses_a", title: "Fix the login", busy: 200, idle: 300)
    try scene.home.add("ses_b", in: "/work/beta", title: "Write tests", busy: 200, idle: 300)
    var memory = Memory.empty
    reading = scene.look(
      [
        Scene.window(10, ["--session", "ses_a"]), Scene.service(20, below: 10),
        Scene.terminals(21, below: 20), Scene.shell(30, below: 21),
        Scene.tool(31, below: 30, for: "ses_a"), Scene.tool(41, below: 21, for: "ses_b"),
        Scene.tool(51, below: 20),
        .make(60, path: "/opt/bin/claude", arguments: ["claude"], cwd: "/work/gamma"),
        .make(70, path: "/opt/bin/node", cwd: nil),
      ], remembering: &memory)
  }

  func json(_ value: some Encodable) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
  }

  func pids(_ rows: JSONValue?) -> [Int64]? {
    rows?.array?.compactMap { $0["pid"]?.integer }
  }

  @Test func `a Session tells which engine it runs in, and its root only when that is its own`()
    throws
  {
    let rows = try #require(try json(SessionsReport(reading))["sessions"]?.array)

    #expect(rows.count == 3)
    for row in rows {
      let (root, engine) = (row["rootPID"]?.integer, row["enginePID"]?.integer)
      switch row["title"]?.string {
      case "Fix the login": #expect((root, engine) == (10, 20))
      // Whoever asks to end the root of this one would ask to end all of them.
      case "Write tests": #expect((root, engine) == (nil, 20))
      default: #expect((root, engine) == (60, nil))
      }
    }
  }

  @Test func `whoever reads the output of a Session finds all it had before`() throws {
    let report = MineReport(
      takenAt: epoch, group: try #require(reading.inventory.session(owning: 31)))

    guard case .object(let fields) = try json(report)["session"] else {
      Issue.record("the Session is no object")
      return
    }
    #expect(
      fields.keys.sorted() == [
        "enginePID", "harness", "id", "lastActivityAt", "memoryBytes", "processCount", "project",
        "projectRoot", "residentBytes", "resumeCommand", "rootPID", "state", "title",
        "workingDirectory",
      ])
  }

  @Test func `a process of an engine is listed there and nowhere else`() throws {
    let report = try json(ProcessesReport(reading, includeUnattributed: true))

    let engines = try #require(report["engines"]?.array)
    #expect(engines.count == 1)
    #expect(engines.first?["harness"] == .string("opencode"))
    #expect(engines.first?["rootPID"] == .integer(20))
    #expect(pids(engines.first?["processes"]) == [20, 21, 51])
    let row = try #require(engines.first?["processes"]?.array?.first)
    #expect(row["name"] == .string("opencode"))
    #expect(row["evidence"] == .string("tree"))

    #expect(pids(report["unattributed"]) == [70])
    let sessions = report["projects"]?.array?.compactMap { $0["sessions"]?.array }.joined()
    #expect(
      Set(sessions?.compactMap { pids($0["processes"]) } ?? []) == [[10, 30, 31], [41], [60]])
  }

  @Test func `a process goes by the name a person knows, and its file is told as before`() throws {
    let report = try json(ProcessesReport(reading, includeUnattributed: true))
    let mine = try json(
      MineReport(takenAt: epoch, group: try #require(reading.inventory.session(owning: 31))))

    func told(_ key: String, of rows: JSONValue?) -> [String?]? {
      rows?.array?.map { $0[key]?.string }
    }
    let engine = report["engines"]?.array?.first?["processes"]
    #expect(told("program", of: engine) == ["OpenCode · server", "opencode-pty", "tool.mjs"])
    #expect(told("name", of: engine) == ["opencode", "opencode-pty", "node"])
    #expect(told("program", of: mine["processes"]) == ["OpenCode", "zsh", "tool.mjs"])
    #expect(told("name", of: mine["processes"]) == ["opencode", "zsh", "node"])
    #expect(told("program", of: report["unattributed"]) == ["node"])
  }

  @Test func `a tool that its application has started is told as a part of it`() throws {
    let application = "/work/gamma/build/Sketches.app/Contents/"
    let sketches = ProcessRecord.make(61, parent: 60, path: application + "MacOS/Sketches")
    let tool = ProcessRecord.make(62, parent: 61, path: application + "Resources/bin/indexer")
    var memory = Memory.empty
    let reading = try OpenCodeScene().look(
      [
        .make(60, path: "/opt/bin/claude", arguments: ["claude"], cwd: "/work/gamma"), sketches,
        tool,
        .make(80, path: "/Applications/Example Editor.app/Contents/MacOS/Electron"),
        .make(
          81, parent: 80, path: "/Applications/Example Editor.app/Contents/Resources/bin/rg"),
      ], remembering: &memory)
    let group = try #require(reading.inventory.session(owning: 62))

    let all = try json(ProcessesReport(reading, includeUnattributed: true))
    let mine = try json(
      MineReport(takenAt: epoch, group: group, catalog: .learned(reading.snapshot.processes)))

    func programs(_ rows: JSONValue?) -> [String?]? { rows?.array?.map { $0["program"]?.string } }
    let session = all["projects"]?.array?.first?["sessions"]?.array?.first
    #expect(programs(all["unattributed"]) == ["Example Editor", "Example Editor · rg"])
    #expect(programs(session?["processes"]) == ["Claude Code", "Sketches", "Sketches · indexer"])
    #expect(programs(mine["processes"]) == ["Claude Code", "Sketches", "Sketches · indexer"])
  }

  @Test func `a person reads the names they know in every list of processes`() throws {
    /// What each process is called in the tables of a text. The memory stands behind the name.
    func names(in text: String) -> [Int32: String] {
      let rows = text.split(separator: "\n").map { $0.split(separator: /\s{2,}/).map(String.init) }
      return rows.reduce(into: [:]) { names, row in
        if let pid = row.first.flatMap({ Int32($0) }) { names[pid] = row.dropLast().last }
      }
    }
    let group = try #require(reading.inventory.session(owning: 31))

    #expect(
      names(in: ProcessesReport(reading, includeUnattributed: true).text) == [
        10: "OpenCode", 30: "zsh", 31: "tool.mjs", 41: "tool.mjs", 60: "Claude Code",
        20: "OpenCode · server", 21: "opencode-pty", 51: "tool.mjs", 70: "node",
      ])
    #expect(
      names(in: MineReport(takenAt: epoch, group: group).text(now: epoch))
        == [10: "OpenCode", 30: "zsh", 31: "tool.mjs"])
  }

  @Test func `a person reads what an engine runs as well`() {
    let text = ProcessesReport(reading, includeUnattributed: false).text

    let lines = text.split(separator: "\n").map(String.init)
    let engine = lines.firstIndex(of: "OpenCode service")
    #expect(engine != nil)
    #expect(
      lines.dropFirst((engine ?? 0) + 2).prefix(3).map {
        $0.split(separator: " ").first.map(String.init)
      } == ["20", "21", "51"])
    #expect(lines.last == "1 processes belong to no Session (--all lists them)")
  }
}
